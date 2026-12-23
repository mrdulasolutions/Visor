import Foundation

/// Lightweight Swift client for connecting any macOS app or agent to the running Visor daemon.
/// Automatically loads the local bearer token from `~/.visor/token` when not explicitly provided.
public final class VisorClient: @unchecked Sendable {
    public let baseURL: URL
    public let token: String?
    private let session: URLSession
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    public init(host: String = "127.0.0.1", port: UInt16 = 47777, token: String? = nil) {
        self.baseURL = URL(string: "http://\(host):\(port)")!
        self.token = token ?? Self.loadLocalToken()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 0 // allow long-lived SSE
        self.session = URLSession(configuration: config)
    }

    public static func loadLocalToken() -> String? {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".visor/token")
        guard let raw = try? String(contentsOf: path, encoding: .utf8) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public func status() async throws -> VisorStatusPayload {
        var req = URLRequest(url: baseURL.appendingPathComponent("status"))
        applyAuth(&req)
        let (data, _) = try await session.data(for: req)
        return try decoder.decode(VisorStatusPayload.self, from: data)
    }

    public func pushTargets(_ targets: [SemanticTarget]) async throws {
        var req = URLRequest(url: baseURL.appendingPathComponent("targets"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try encoder.encode(targets)
        applyAuth(&req)
        _ = try await session.data(for: req)
    }

    public func clearTargets() async throws {
        var req = URLRequest(url: baseURL.appendingPathComponent("targets"))
        req.httpMethod = "DELETE"
        applyAuth(&req)
        _ = try await session.data(for: req)
    }

    public func eventStream() -> AsyncThrowingStream<VisorEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var req = URLRequest(url: baseURL.appendingPathComponent("events"))
                req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                applyAuth(&req)
                do {
                    let (bytes, _) = try await session.bytes(for: req)
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        guard line.hasPrefix("data: ") else { continue }
                        let json = String(line.dropFirst(6))
                        if let data = json.data(using: .utf8),
                           let event = try? decoder.decode(VisorEvent.self, from: data) {
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func applyAuth(_ request: inout URLRequest) {
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
    }
}
