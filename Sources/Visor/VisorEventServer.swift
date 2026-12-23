import Foundation
import Network
import Security
import VisorKit

/// Hardened localhost HTTP + SSE server on 127.0.0.1:47777.
/// Protects all telemetry/target endpoints with a per-user bearer token saved to `~/.visor/token` (mode 0600),
/// preventing random browser tabs from reading gaze/friction data.
final class VisorEventServer: @unchecked Sendable {
    let port: UInt16
    let authToken: String
    var onTargetsUpdated: (@Sendable ([SemanticTarget]) -> Void)?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.visor.eventserver")
    private var sseClients: [ObjectIdentifier: NWConnection] = [:]
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let statusLock = NSLock()
    private var latestStatus = VisorStatusPayload(
        running: true,
        cameraActive: false,
        faceDetected: false,
        lockedTargetId: nil,
        lockedTargetLabel: nil,
        friction: 0.08,
        zone: .green,
        calibratedSamples: 0,
        fps: 0,
        pointerFallback: false
    )

    init(port: UInt16 = 47777) {
        self.port = port
        self.authToken = Self.loadOrCreateToken()
        self.encoder.outputFormatting = [.withoutEscapingSlashes]
    }

    func updateStatus(_ payload: VisorStatusPayload) {
        statusLock.lock()
        latestStatus = payload
        statusLock.unlock()
    }

    private func readStatus() -> VisorStatusPayload {
        statusLock.lock()
        defer { statusLock.unlock() }
        return latestStatus
    }

    private static func loadOrCreateToken() -> String {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".visor")
        let tokenURL = dir.appendingPathComponent("token")
        if let existing = try? String(contentsOf: tokenURL, encoding: .utf8) {
            let trimmed = existing.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 24 { return trimmed }
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        try? token.write(to: tokenURL, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tokenURL.path)
        return token
    }

    func start() {
        guard listener == nil else { return }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }

        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: nwPort)
        params.allowLocalEndpointReuse = true

        do {
            let listener = try NWListener(using: params)
            listener.newConnectionHandler = { [weak self] conn in
                self?.handleNewConnection(conn)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            // Silently ignore if port is already occupied.
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            for conn in self.sseClients.values { conn.cancel() }
            self.sseClients.removeAll()
            self.listener?.cancel()
            self.listener = nil
        }
    }

    func broadcast(_ event: VisorEvent) {
        guard let data = try? encoder.encode(event),
              let json = String(data: data, encoding: .utf8) else { return }
        let frame = "event: \(event.type.rawValue)\ndata: \(json)\n\n"
        guard let frameData = frame.data(using: .utf8) else { return }

        queue.async { [weak self] in
            guard let self else { return }
            for (id, conn) in self.sseClients {
                conn.send(content: frameData, completion: .contentProcessed { [weak self] error in
                    if error != nil {
                        self?.queue.async {
                            self?.sseClients.removeValue(forKey: id)
                            conn.cancel()
                        }
                    }
                })
            }
        }
    }

    private func handleNewConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        receiveRequest(on: conn, buffer: Data())
    }

    private func receiveRequest(on conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if error != nil && !isComplete {
                conn.cancel()
                return
            }

            var accumulated = buffer
            if let data { accumulated.append(data) }

            if let headerRange = accumulated.range(of: Data("\r\n\r\n".utf8)) {
                let headerData = accumulated.subdata(in: accumulated.startIndex..<headerRange.lowerBound)
                let bodySoFar = accumulated.subdata(in: headerRange.upperBound..<accumulated.endIndex)
                let headerText = String(data: headerData, encoding: .utf8) ?? ""
                let contentLength = self.parseContentLength(headerText)

                if bodySoFar.count < contentLength {
                    self.receiveRequest(on: conn, buffer: accumulated)
                    return
                }

                let body = bodySoFar.prefix(contentLength)
                self.routeRequest(conn: conn, headerText: headerText, body: Data(body))
            } else if accumulated.count > 131072 || isComplete {
                conn.cancel()
            } else {
                self.receiveRequest(on: conn, buffer: accumulated)
            }
        }
    }

    private func routeRequest(conn: NWConnection, headerText: String, body: Data) {
        let firstLine = headerText.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendHTTP(conn: conn, status: "400 Bad Request", contentType: "application/json", body: #"{"error":"bad_request"}"#)
            return
        }

        let method = String(parts[0])
        let fullTarget = String(parts[1])
        let splitTarget = fullTarget.split(separator: "?", maxSplits: 1)
        let path = String(splitTarget[0])
        let query = splitTarget.count > 1 ? String(splitTarget[1]) : ""

        // Public health check only — leaks zero biometric/gaze telemetry.
        if method == "GET" && path == "/" {
            let info = #"{"service":"Visor","version":"0.2.0","authRequired":true,"tokenPath":"~/.visor/token","endpoints":["GET /status","GET /events","POST /targets","DELETE /targets"]}"#
            sendHTTP(conn: conn, status: "200 OK", contentType: "application/json", body: info)
            return
        }

        guard isAuthorized(headerText: headerText, query: query) else {
            sendHTTP(conn: conn, status: "401 Unauthorized", contentType: "application/json", body: #"{"error":"unauthorized","hint":"Pass Authorization: Bearer <~/.visor/token>"}"#)
            return
        }

        switch (method, path) {
        case ("GET", "/status"):
            if let data = try? encoder.encode(readStatus()),
               let json = String(data: data, encoding: .utf8) {
                sendHTTP(conn: conn, status: "200 OK", contentType: "application/json", body: json)
            } else {
                sendHTTP(conn: conn, status: "200 OK", contentType: "application/json", body: #"{"running":true}"#)
            }

        case ("GET", "/events"):
            let headers = [
                "HTTP/1.1 200 OK",
                "Content-Type: text/event-stream",
                "Cache-Control: no-cache",
                "Connection: keep-alive",
                "",
                ": connected to Visor intent stream\n\n"
            ].joined(separator: "\r\n")
            let id = ObjectIdentifier(conn)
            sseClients[id] = conn
            conn.send(content: headers.data(using: .utf8), completion: .contentProcessed { [weak self] error in
                if error != nil {
                    self?.queue.async {
                        self?.sseClients.removeValue(forKey: id)
                        conn.cancel()
                    }
                }
            })

        case ("POST", "/targets"):
            do {
                let targets = try decoder.decode([SemanticTarget].self, from: body)
                onTargetsUpdated?(targets)
                sendHTTP(conn: conn, status: "200 OK", contentType: "application/json", body: #"{"ok":true,"count":\#(targets.count)}"#)
            } catch {
                sendHTTP(conn: conn, status: "400 Bad Request", contentType: "application/json", body: #"{"error":"invalid_targets_json"}"#)
            }

        case ("DELETE", "/targets"):
            onTargetsUpdated?([])
            sendHTTP(conn: conn, status: "200 OK", contentType: "application/json", body: #"{"ok":true,"count":0}"#)

        default:
            sendHTTP(conn: conn, status: "404 Not Found", contentType: "application/json", body: #"{"error":"not_found"}"#)
        }
    }

    private func isAuthorized(headerText: String, query: String) -> Bool {
        for line in headerText.components(separatedBy: "\r\n") {
            let lower = line.lowercased()
            if lower.hasPrefix("authorization:") {
                let val = line.dropFirst("authorization:".count).trimmingCharacters(in: .whitespaces)
                if val.lowercased().hasPrefix("bearer ") {
                    let candidate = String(val.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                    if constantTimeEqual(candidate, authToken) { return true }
                }
            }
        }
        for pair in query.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2 && kv[0] == "token" {
                let candidate = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                if constantTimeEqual(candidate, authToken) { return true }
            }
        }
        return false
    }

    private func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.utf8)
        let bb = Array(b.utf8)
        guard ab.count == bb.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<ab.count { diff |= (ab[i] ^ bb[i]) }
        return diff == 0
    }

    private func sendHTTP(conn: NWConnection, status: String, contentType: String, body: String) {
        let bodyData = body.data(using: .utf8) ?? Data()
        let headers = [
            "HTTP/1.1 \(status)",
            "Content-Type: \(contentType)",
            "Content-Length: \(bodyData.count)",
            "Connection: close",
            "",
            ""
        ].joined(separator: "\r\n")
        var response = headers.data(using: .utf8) ?? Data()
        response.append(bodyData)
        conn.send(content: response, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func parseContentLength(_ headerText: String) -> Int {
        for line in headerText.components(separatedBy: "\r\n") {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let value = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                return Int(value) ?? 0
            }
        }
        return 0
    }
}
