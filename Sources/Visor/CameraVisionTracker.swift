import Foundation
@preconcurrency import AVFoundation
import Vision
import CoreGraphics
import VisorKit

/// Runs AVFoundation + Apple Vision locally on a dedicated queue.
/// Zero cloud calls, zero external models, ~30-60 fps on Apple Silicon.
final class CameraVisionTracker: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    var onFrame: (@Sendable (VisionFrameSample) -> Void)?
    var onStatusChange: (@Sendable (Bool, String) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.visor.camera.session", qos: .userInteractive)
    private let visionQueue = DispatchQueue(label: "com.visor.camera.vision", qos: .userInteractive)
    private let videoOutput = AVCaptureVideoDataOutput()

    private var isConfigured = false
    private var isRunning = false
    private var lastFrameTimestamp: TimeInterval = 0
    private var smoothedFPS: Double = 0
    private var processingFrame = false

    private(set) var currentFPS: Double = 0

    func start() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            startSessionOnQueue()
        case .notDetermined:
            onStatusChange?(false, "Requesting camera access…")
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }
                if granted {
                    self.startSessionOnQueue()
                } else {
                    self.onStatusChange?(false, "Camera denied — pointer mode active")
                }
            }
        case .denied, .restricted:
            onStatusChange?(false, "Camera blocked in System Settings — pointer mode active")
        @unknown default:
            onStatusChange?(false, "Camera unavailable")
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.isRunning else { return }
            self.session.stopRunning()
            self.isRunning = false
            self.onStatusChange?(false, "Camera paused")
        }
    }

    private func startSessionOnQueue() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                guard self.configureSession() else {
                    self.onStatusChange?(false, "No webcam detected — pointer mode active")
                    return
                }
                self.isConfigured = true
            }
            if !self.isRunning {
                self.session.startRunning()
                self.isRunning = true
                self.onStatusChange?(true, "Tracking live")
            }
        }
    }

    private func configureSession() -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        session.sessionPreset = .hd1280x720

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(for: .video) else {
            return false
        }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else { return false }
            session.addInput(input)
        } catch {
            return false
        }

        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        videoOutput.setSampleBufferDelegate(self, queue: visionQueue)

        guard session.canAddOutput(videoOutput) else { return false }
        session.addOutput(videoOutput)

        return true
    }

    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard !processingFrame else { return }
        processingFrame = true
        defer { processingFrame = false }

        let now = Date().timeIntervalSince1970
        if lastFrameTimestamp > 0 {
            let dt = now - lastFrameTimestamp
            if dt > 0.001 {
                let instFPS = 1.0 / dt
                smoothedFPS = smoothedFPS == 0 ? instFPS : smoothedFPS * 0.88 + instFPS * 0.12
                currentFPS = smoothedFPS
            }
        }
        lastFrameTimestamp = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let request = VNDetectFaceLandmarksRequest()
        request.revision = VNDetectFaceLandmarksRequestRevision3
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])

        do {
            try handler.perform([request])
        } catch {
            return
        }

        guard let faces = request.results,
              let face = faces.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }),
              let landmarks = face.landmarks else {
            let empty = VisionFrameSample(
                timestamp: now,
                faceDetected: false,
                yaw: 0, pitch: 0, roll: 0,
                leftEAR: 0, rightEAR: 0,
                pupilOffsetX: 0, pupilOffsetY: 0,
                browHeightRatio: 0, faceWidth: 0,
                previewPoints: [],
                previewBBox: .zero
            )
            onFrame?(empty)
            return
        }

        let bbox = face.boundingBox

        // Clean, full-lever-arm head orientation blended with Apple's native 3D face pose.
        // Pre-filtered with a gentle EMA so zero single-frame spikes ever reach the calibrator.
        let geoYaw = -estimateYaw(landmarks: landmarks)
        let rawYaw = face.yaw.map { (-$0.doubleValue) * 0.55 + geoYaw * 0.45 } ?? geoYaw
        let yaw = smoothYaw(rawYaw)

        let geoPitch = estimatePitch(landmarks: landmarks)
        let rawPitch = face.pitch.map { $0.doubleValue * 0.55 + geoPitch * 0.45 } ?? geoPitch
        let pitch = smoothPitch(rawPitch)
        let roll = face.roll?.doubleValue ?? 0

        let leftEAR = computeEAR(region: landmarks.leftEye)
        let rightEAR = computeEAR(region: landmarks.rightEye)

        // Pupil offset inside eye boxes (mirrored X so looking right is positive).
        let leftOffset = pupilOffset(eye: landmarks.leftEye, pupil: landmarks.leftPupil)
        let rightOffset = pupilOffset(eye: landmarks.rightEye, pupil: landmarks.rightPupil)
        let avgPupilX = -((leftOffset.x + rightOffset.x) * 0.5)
        let avgPupilY = (leftOffset.y + rightOffset.y) * 0.5

        // Brow-to-eye vertical height ratio (lower = furrowed brow / squint).
        let browRatio = computeBrowHeightRatio(landmarks: landmarks)

        // Compact wireframe points for the optional Visor mini HUD preview (normalized 0..1 top-left mirrored).
        var previewPoints: [CGPoint] = []
        let regions: [VNFaceLandmarkRegion2D?] = [
            landmarks.leftEye, landmarks.rightEye,
            landmarks.leftEyebrow, landmarks.rightEyebrow,
            landmarks.noseCrest, landmarks.outerLips
        ]
        for region in regions {
            guard let region else { continue }
            for p in region.normalizedPoints {
                let imgX = bbox.origin.x + p.x * bbox.size.width
                let imgY = bbox.origin.y + p.y * bbox.size.height
                previewPoints.append(CGPoint(x: 1.0 - imgX, y: 1.0 - imgY))
            }
        }
        let mirroredBBox = CGRect(
            x: 1.0 - (bbox.origin.x + bbox.size.width),
            y: 1.0 - (bbox.origin.y + bbox.size.height),
            width: bbox.size.width,
            height: bbox.size.height
        )

        let sample = VisionFrameSample(
            timestamp: now,
            faceDetected: true,
            yaw: yaw,
            pitch: pitch,
            roll: roll,
            leftEAR: leftEAR,
            rightEAR: rightEAR,
            pupilOffsetX: avgPupilX,
            pupilOffsetY: avgPupilY,
            browHeightRatio: browRatio,
            faceWidth: Double(bbox.size.width),
            previewPoints: previewPoints,
            previewBBox: mirroredBBox
        )
        onFrame?(sample)
    }

    // MARK: - Landmark Geometry Helpers

    private func computeEAR(region: VNFaceLandmarkRegion2D?) -> Double {
        guard let pts = region?.normalizedPoints, pts.count >= 4 else { return 0.28 }
        // Find widest horizontal axis between eye corners (roll-invariant!)
        var leftCorner = pts[0]
        var rightCorner = pts[0]
        for p in pts {
            if p.x < leftCorner.x { leftCorner = p }
            if p.x > rightCorner.x { rightCorner = p }
        }
        let dx = rightCorner.x - leftCorner.x
        let dy = rightCorner.y - leftCorner.y
        let eyeWidth = hypot(dx, dy)
        guard eyeWidth > 0.002 else { return 0.28 }

        // Unit normal perpendicular to the eye corner axis
        let nx = -dy / eyeWidth
        let ny = dx / eyeWidth

        var minProj: CGFloat = .greatestFiniteMagnitude
        var maxProj: CGFloat = -.greatestFiniteMagnitude
        for p in pts {
            let proj = (p.x - leftCorner.x) * nx + (p.y - leftCorner.y) * ny
            if proj < minProj { minProj = proj }
            if proj > maxProj { maxProj = proj }
        }
        return Double((maxProj - minProj) / eyeWidth)
    }

    private func pupilOffset(eye: VNFaceLandmarkRegion2D?, pupil: VNFaceLandmarkRegion2D?) -> CGPoint {
        guard let eyePts = eye?.normalizedPoints, !eyePts.isEmpty,
              let pupilPt = pupil?.normalizedPoints.first else {
            return .zero
        }
        var minX = eyePts[0].x, maxX = eyePts[0].x
        var minY = eyePts[0].y, maxY = eyePts[0].y
        for p in eyePts {
            if p.x < minX { minX = p.x }
            if p.x > maxX { maxX = p.x }
            if p.y < minY { minY = p.y }
            if p.y > maxY { maxY = p.y }
        }
        let cx = (minX + maxX) * 0.5
        let cy = (minY + maxY) * 0.5
        let halfW = max(0.005, (maxX - minX) * 0.5)
        let halfH = max(0.005, (maxY - minY) * 0.5)
        return CGPoint(
            x: max(-1.0, min(1.0, (pupilPt.x - cx) / halfW)),
            y: max(-1.0, min(1.0, (pupilPt.y - cy) / halfH))
        )
    }

    private func computeBrowHeightRatio(landmarks: VNFaceLandmarks2D) -> Double {
        let eyeY = meanY(landmarks.leftEye, landmarks.rightEye)
        let browY = meanY(landmarks.leftEyebrow, landmarks.rightEyebrow)
        guard let eyeY, let browY else { return 0.125 }
        return max(0.0, browY - eyeY)
    }

    private func meanY(_ a: VNFaceLandmarkRegion2D?, _ b: VNFaceLandmarkRegion2D?) -> Double? {
        var sum = 0.0
        var count = 0.0
        for region in [a, b] {
            guard let pts = region?.normalizedPoints else { continue }
            for p in pts {
                sum += Double(p.y)
                count += 1.0
            }
        }
        return count > 0 ? sum / count : nil
    }

    private func estimateYaw(landmarks: VNFaceLandmarks2D) -> Double {
        guard let leftEye = center(of: landmarks.leftEye),
              let rightEye = center(of: landmarks.rightEye),
              let noseTip = landmarks.noseCrest?.normalizedPoints.last ?? center(of: landmarks.nose) else { return 0 }
        let eyeMidX = (leftEye.x + rightEye.x) * 0.5
        let eyeSpan = max(0.05, abs(rightEye.x - leftEye.x))
        return Double((noseTip.x - eyeMidX) / eyeSpan) * 1.4
    }

    private func estimatePitch(landmarks: VNFaceLandmarks2D) -> Double {
        guard let leftEye = center(of: landmarks.leftEye),
              let rightEye = center(of: landmarks.rightEye),
              let lips = center(of: landmarks.outerLips),
              let noseTip = landmarks.noseCrest?.normalizedPoints.last ?? center(of: landmarks.nose) else { return 0 }
        let eyeY = (leftEye.y + rightEye.y) * 0.5
        let span = max(0.08, eyeY - lips.y)
        let rel = Double((noseTip.y - lips.y) / span)
        // Higher nose relative to eye-mouth span = tilting chin up (+).
        return (rel - 0.48) * 1.9
    }

    private var filteredYaw: Double?
    private var filteredPitch: Double?

    private func smoothYaw(_ value: Double) -> Double {
        guard let prev = filteredYaw else { filteredYaw = value; return value }
        let next = prev + (value - prev) * 0.30
        filteredYaw = next
        return next
    }

    private func smoothPitch(_ value: Double) -> Double {
        guard let prev = filteredPitch else { filteredPitch = value; return value }
        let next = prev + (value - prev) * 0.30
        filteredPitch = next
        return next
    }

    private func center(of region: VNFaceLandmarkRegion2D?) -> CGPoint? {
        guard let pts = region?.normalizedPoints, !pts.isEmpty else { return nil }
        var sx: CGFloat = 0, sy: CGFloat = 0
        for p in pts { sx += p.x; sy += p.y }
        return CGPoint(x: sx / CGFloat(pts.count), y: sy / CGFloat(pts.count))
    }
}
