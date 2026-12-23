import Foundation
import CoreGraphics

public enum FrictionZone: String, Codable, Sendable {
    case green
    case amber
    case red

    public var label: String {
        switch self {
        case .green: return "CALM"
        case .amber: return "UNSURE"
        case .red: return "STOP"
        }
    }
}

public enum VisorEventType: String, Codable, Sendable {
    case lock = "LOCK"
    case unlock = "UNLOCK"
    case commit = "COMMIT"
    case friction = "FRICTION"
    case abort = "ABORT"
}

public enum CommitMethod: String, Codable, Sendable {
    case longBlink = "long_blink"
    case doubleBlink = "double_blink"
    case manual = "manual"
}

public enum AbortReason: String, Codable, Sendable {
    case headShake = "head_shake"
    case lookAway = "look_away"
    case eyesClosed = "eyes_closed"
    case manual = "manual"
}

public struct SerializableRect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(_ rect: CGRect) {
        self.x = rect.origin.x
        self.y = rect.origin.y
        self.width = rect.size.width
        self.height = rect.size.height
    }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

public struct SemanticTarget: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var subtitle: String
    public var kind: String
    public var destructive: Bool
    public var bounds: SerializableRect
    public var source: String

    public init(
        id: String,
        title: String,
        subtitle: String = "",
        kind: String = "external",
        destructive: Bool = false,
        bounds: SerializableRect,
        source: String = "external"
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.destructive = destructive
        self.bounds = bounds
        self.source = source
    }

    public var cgRect: CGRect { bounds.cgRect }
}

public struct VisorEvent: Identifiable, Codable, Sendable {
    public let id: UUID
    public let type: VisorEventType
    public let timestamp: TimeInterval
    public let targetId: String?
    public let label: String?
    public let bounds: SerializableRect?
    public let method: String?
    public let reason: String?
    public let friction: Double?
    public let zone: FrictionZone?

    public init(
        type: VisorEventType,
        targetId: String? = nil,
        label: String? = nil,
        bounds: CGRect? = nil,
        method: String? = nil,
        reason: String? = nil,
        friction: Double? = nil,
        zone: FrictionZone? = nil,
        timestamp: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.id = UUID()
        self.type = type
        self.timestamp = timestamp
        self.targetId = targetId
        self.label = label
        self.bounds = bounds.map { SerializableRect($0) }
        self.method = method
        self.reason = reason
        self.friction = friction
        self.zone = zone
    }

    public var summaryLine: String {
        switch type {
        case .lock:
            return "LOCK · \(label ?? targetId ?? "target")"
        case .unlock:
            return "UNLOCK"
        case .commit:
            return "COMMIT (\(method ?? "blink")) · \(label ?? targetId ?? "target")"
        case .friction:
            let pct = Int(((friction ?? 0) * 100).rounded())
            return "FRICTION \(pct)% · \(zone?.label ?? "")\(reason.map { " (\($0))" } ?? "")"
        case .abort:
            return "ABORT (\(reason ?? "override"))\(label.map { " · \($0)" } ?? "")"
        }
    }
}

public struct VisionFrameSample: Sendable {
    public let timestamp: TimeInterval
    public let faceDetected: Bool
    public let yaw: Double
    public let pitch: Double
    public let roll: Double
    public let leftEAR: Double
    public let rightEAR: Double
    public let pupilOffsetX: Double
    public let pupilOffsetY: Double
    public let browHeightRatio: Double
    public let faceWidth: Double
    public let previewPoints: [CGPoint]
    public let previewBBox: CGRect

    public init(
        timestamp: TimeInterval,
        faceDetected: Bool,
        yaw: Double,
        pitch: Double,
        roll: Double,
        leftEAR: Double,
        rightEAR: Double,
        pupilOffsetX: Double,
        pupilOffsetY: Double,
        browHeightRatio: Double,
        faceWidth: Double,
        previewPoints: [CGPoint] = [],
        previewBBox: CGRect = .zero
    ) {
        self.timestamp = timestamp
        self.faceDetected = faceDetected
        self.yaw = yaw
        self.pitch = pitch
        self.roll = roll
        self.leftEAR = leftEAR
        self.rightEAR = rightEAR
        self.pupilOffsetX = pupilOffsetX
        self.pupilOffsetY = pupilOffsetY
        self.browHeightRatio = browHeightRatio
        self.faceWidth = faceWidth
        self.previewPoints = previewPoints
        self.previewBBox = previewBBox
    }

    public var averageEAR: Double { (leftEAR + rightEAR) * 0.5 }

    public var effectiveEAR: Double {
        let hi = max(leftEAR, rightEAR)
        let lo = min(leftEAR, rightEAR)
        if abs(yaw) > 0.14 {
            return lo * 0.35 + hi * 0.65
        }
        return (leftEAR + rightEAR) * 0.5
    }

    public var headFeatureVector: [Double] { [1.0, yaw, pitch] }
    public var featureVector: [Double] { [1.0, yaw, pitch, pupilOffsetX, pupilOffsetY] }
}

public enum BlinkSensitivity: String, CaseIterable, Codable, Sendable {
    case easy
    case balanced
    case strict

    public var label: String {
        switch self {
        case .easy: return "EASY"
        case .balanced: return "MED"
        case .strict: return "STRICT"
        }
    }

    public var closeRatio: Double {
        switch self {
        case .easy: return 0.78
        case .balanced: return 0.72
        case .strict: return 0.65
        }
    }

    public var longBlinkMin: TimeInterval {
        switch self {
        case .easy: return 0.25
        case .balanced: return 0.30
        case .strict: return 0.38
        }
    }
}

public enum BlinkFeedbackKind: String, Sendable {
    case none
    case shortIgnored
    case longCommit
    case doubleCommit
    case extendedAbort
    case safeLockBlocked
}

public struct BlinkFeedback: Equatable, Sendable {
    public let kind: BlinkFeedbackKind
    public let durationMs: Int
    public let timestamp: TimeInterval

    public init(kind: BlinkFeedbackKind, durationMs: Int, timestamp: TimeInterval) {
        self.kind = kind
        self.durationMs = durationMs
        self.timestamp = timestamp
    }

    public var label: String {
        switch kind {
        case .none: return "Open"
        case .shortIgnored: return "Natural blink (\(durationMs)ms) — ignored"
        case .longCommit: return "Long blink (\(durationMs)ms) — COMMIT!"
        case .doubleCommit: return "Double blink — COMMIT!"
        case .extendedAbort: return "Eyes closed (\(durationMs)ms) — ABORT"
        case .safeLockBlocked: return "Safe-lock blocked blink"
        }
    }
}

public struct AgentProposalCard: Identifiable, Equatable, Sendable {
    public enum Status: String, Sendable {
        case pending
        case committed
        case aborted
    }

    public let id: String
    public let title: String
    public let subtitle: String
    public let kind: String
    public let detail: String
    public let destructive: Bool
    public var progress: Double
    public var status: Status
    public var statusNote: String?
    public var durationSeconds: Double

    public init(
        id: String,
        title: String,
        subtitle: String,
        kind: String,
        detail: String,
        destructive: Bool,
        progress: Double,
        status: Status = .pending,
        statusNote: String? = nil,
        durationSeconds: Double
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.detail = detail
        self.destructive = destructive
        self.progress = progress
        self.status = status
        self.statusNote = statusNote
        self.durationSeconds = durationSeconds
    }
}

public struct HUDPulse: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case commit
        case abort
    }
    public let id: UUID
    public let kind: Kind
    public let bounds: CGRect
    public let label: String
    public let timestamp: TimeInterval

    public init(id: UUID, kind: Kind, bounds: CGRect, label: String, timestamp: TimeInterval) {
        self.id = id
        self.kind = kind
        self.bounds = bounds
        self.label = label
        self.timestamp = timestamp
    }
}

public struct VisorStatusPayload: Codable, Sendable {
    public let running: Bool
    public let cameraActive: Bool
    public let faceDetected: Bool
    public let lockedTargetId: String?
    public let lockedTargetLabel: String?
    public let friction: Double
    public let zone: FrictionZone
    public let calibratedSamples: Int
    public let fps: Double
    public let pointerFallback: Bool

    public init(
        running: Bool,
        cameraActive: Bool,
        faceDetected: Bool,
        lockedTargetId: String?,
        lockedTargetLabel: String?,
        friction: Double,
        zone: FrictionZone,
        calibratedSamples: Int,
        fps: Double,
        pointerFallback: Bool
    ) {
        self.running = running
        self.cameraActive = cameraActive
        self.faceDetected = faceDetected
        self.lockedTargetId = lockedTargetId
        self.lockedTargetLabel = lockedTargetLabel
        self.friction = friction
        self.zone = zone
        self.calibratedSamples = calibratedSamples
        self.fps = fps
        self.pointerFallback = pointerFallback
    }
}
