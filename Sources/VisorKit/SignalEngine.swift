import Foundation
import CoreGraphics

public struct SignalEngineOutput: Sendable {
    public var gazePoint: CGPoint
    public var dwellCandidateId: String?
    public var dwellProgress: Double
    public var lockedTarget: SemanticTarget?
    public var blinkCharge: Double
    public var isEyeClosed: Bool
    public var blinkThreshold: Double
    public var baselineEAR: Double
    public var blinkFeedback: BlinkFeedback?
    public var friction: Double
    public var frictionZone: FrictionZone
    public var frictionReason: String?
    public var blinkSafeLocked: Bool
    public var emittedEvents: [VisorEvent]
}

public final class SignalEngine {
    // Dwell & magnetic Schmitt-trigger detent parameters
    private let dwellDuration: TimeInterval = 0.24
    private let unlockGraceDuration: TimeInterval = 0.40
    private let snapRadius: CGFloat = 140

    // Blink parameters (tunable via BlinkSensitivity)
    public var blinkSensitivity: BlinkSensitivity = .balanced
    private let minNaturalBlink: TimeInterval = 0.06
    private let maxNaturalBlink: TimeInterval = 0.24
    private var longBlinkCommitMin: TimeInterval { blinkSensitivity.longBlinkMin }
    private let longBlinkChargeStart: TimeInterval = 0.14
    private let eyesClosedAbortMin: TimeInterval = 0.85
    private let doubleBlinkWindow: TimeInterval = 0.56
    private let commitCooldown: TimeInterval = 0.75

    // Head-shake & look-away parameters
    private let shakeWindow: TimeInterval = 0.68
    private let shakeYawThreshold: Double = 0.075
    private let lookAwayYawThreshold: Double = 0.44
    private let lookAwayDuration: TimeInterval = 0.48
    private let abortCooldown: TimeInterval = 1.0

    // State
    public private(set) var lockedTargetId: String?
    private var lastLockedTarget: SemanticTarget?
    private var candidateTargetId: String?
    private var candidateStartTime: TimeInterval = 0
    private var outOfLockStartTime: TimeInterval?

    // Blink state
    private var baselineEAR: Double = 0.285
    private var eyeClosed = false
    private var blinkStartTime: TimeInterval = 0
    private var lastShortBlinkEndTime: TimeInterval = 0
    private var longBlinkFiredThisClosure = false
    private var eyesClosedAbortFired = false
    private var lastCommitTime: TimeInterval = 0
    private var lastAbortTime: TimeInterval = 0

    // Head-shake state
    private var yawHistory: [(t: TimeInterval, yaw: Double)] = []
    private var lookAwayStartTime: TimeInterval?

    // Passive friction state
    private var baselineBrowRatio: Double = 0.125
    private var baselineFaceWidth: Double = 0.28
    private var gazeHistory: [(t: TimeInterval, pt: CGPoint)] = []
    private var smoothedFriction: Double = 0.08
    private var lastZone: FrictionZone = .green
    private var lastFrictionEventTime: TimeInterval = 0
    private var lastEmittedFrictionValue: Double = 0.08
    private var calibrationReady = false
    private var baselineSamples = 0
    private var lastBlinkFeedback: BlinkFeedback?

    public init() {}

    public func resetTransientState() {
        lockedTargetId = nil
        lastLockedTarget = nil
        candidateTargetId = nil
        outOfLockStartTime = nil
        eyeClosed = false
        longBlinkFiredThisClosure = false
        eyesClosedAbortFired = false
        lookAwayStartTime = nil
        yawHistory.removeAll()
        gazeHistory.removeAll()
    }

    public func updateWithPointer(
        pointerPoint: CGPoint,
        targets: [SemanticTarget],
        timestamp: TimeInterval
    ) -> SignalEngineOutput {
        var events: [VisorEvent] = []
        let locked = updateDwellLock(gazePoint: pointerPoint, targets: targets, timestamp: timestamp, events: &events)
        let zone = zoneFor(friction: smoothedFriction)
        return SignalEngineOutput(
            gazePoint: pointerPoint,
            dwellCandidateId: candidateTargetId,
            dwellProgress: currentDwellProgress(timestamp: timestamp),
            lockedTarget: locked,
            blinkCharge: 0,
            isEyeClosed: false,
            blinkThreshold: currentCloseThreshold(),
            baselineEAR: baselineEAR,
            blinkFeedback: lastBlinkFeedback,
            friction: smoothedFriction,
            frictionZone: zone,
            frictionReason: nil,
            blinkSafeLocked: isSafeLocked(target: locked, zone: zone),
            emittedEvents: events
        )
    }

    public func process(
        sample: VisionFrameSample,
        predictedGaze: CGPoint,
        targets: [SemanticTarget],
        externalPointerFallbackPoint: CGPoint? = nil
    ) -> SignalEngineOutput {
        var events: [VisorEvent] = []
        let t = sample.timestamp
        let gaze = externalPointerFallbackPoint ?? predictedGaze

        guard sample.faceDetected else {
            lookAwayStartTime = nil
            return SignalEngineOutput(
                gazePoint: gaze,
                dwellCandidateId: candidateTargetId,
                dwellProgress: 0,
                lockedTarget: lockedTargetId.flatMap { id in targets.first(where: { $0.id == id }) },
                blinkCharge: 0,
                isEyeClosed: false,
                blinkThreshold: currentCloseThreshold(),
                baselineEAR: baselineEAR,
                blinkFeedback: lastBlinkFeedback,
                friction: smoothedFriction,
                frictionZone: zoneFor(friction: smoothedFriction),
                frictionReason: "face_lost",
                blinkSafeLocked: true,
                emittedEvents: events
            )
        }

        let ear = sample.effectiveEAR
        if !eyeClosed && ear > 0.18 && abs(sample.yaw) < 0.22 {
            let rate = baselineSamples < 25 ? 0.12 : 0.015
            baselineEAR += (ear - baselineEAR) * rate
            if sample.browHeightRatio > 0.04 {
                baselineBrowRatio += (sample.browHeightRatio - baselineBrowRatio) * rate
            }
            if sample.faceWidth > 0.08 {
                baselineFaceWidth += (sample.faceWidth - baselineFaceWidth) * (baselineSamples < 25 ? 0.10 : 0.008)
            }
            baselineSamples += 1
            if baselineSamples >= 12 { calibrationReady = true }
        }

        let (friction, frictionReason) = updateFriction(sample: sample, gaze: gaze, timestamp: t, events: &events)
        let zone = zoneFor(friction: friction)

        let locked: SemanticTarget?
        if !eyeClosed {
            locked = updateDwellLock(gazePoint: gaze, targets: targets, timestamp: t, events: &events)
        } else {
            locked = lockedTargetId.flatMap { id in targets.first(where: { $0.id == id }) } ?? lastLockedTarget
        }

        updateAbortSignals(sample: sample, locked: locked, timestamp: t, events: &events)

        let safeLocked = isSafeLocked(target: locked, zone: zone)
        let blinkCharge = updateBlinkClassifier(
            ear: ear,
            locked: locked,
            zone: zone,
            safeLocked: safeLocked,
            friction: friction,
            timestamp: t,
            events: &events
        )

        return SignalEngineOutput(
            gazePoint: gaze,
            dwellCandidateId: candidateTargetId,
            dwellProgress: currentDwellProgress(timestamp: t),
            lockedTarget: locked,
            blinkCharge: blinkCharge,
            isEyeClosed: eyeClosed,
            blinkThreshold: currentCloseThreshold(),
            baselineEAR: baselineEAR,
            blinkFeedback: lastBlinkFeedback,
            friction: friction,
            frictionZone: zone,
            frictionReason: frictionReason,
            blinkSafeLocked: safeLocked,
            emittedEvents: events
        )
    }

    private func currentCloseThreshold() -> Double {
        max(0.125, min(0.245, baselineEAR * blinkSensitivity.closeRatio))
    }

    private func updateDwellLock(
        gazePoint: CGPoint,
        targets: [SemanticTarget],
        timestamp: TimeInterval,
        events: inout [VisorEvent]
    ) -> SemanticTarget? {
        guard !targets.isEmpty else {
            if lockedTargetId != nil {
                lockedTargetId = nil
                lastLockedTarget = nil
                events.append(VisorEvent(type: .unlock, timestamp: timestamp))
            }
            candidateTargetId = nil
            return nil
        }

        let hit = findMagneticTarget(at: gazePoint, in: targets, currentLockedId: lockedTargetId)

        if let hit {
            outOfLockStartTime = nil
            if hit.id == lockedTargetId {
                lastLockedTarget = hit
                candidateTargetId = nil
                return hit
            }
            if candidateTargetId != hit.id {
                candidateTargetId = hit.id
                candidateStartTime = timestamp
            } else if timestamp - candidateStartTime >= dwellDuration {
                lockedTargetId = hit.id
                lastLockedTarget = hit
                candidateTargetId = nil
                events.append(VisorEvent(
                    type: .lock,
                    targetId: hit.id,
                    label: hit.title,
                    bounds: hit.cgRect,
                    friction: smoothedFriction,
                    zone: zoneFor(friction: smoothedFriction),
                    timestamp: timestamp
                ))
                return hit
            }
        } else {
            candidateTargetId = nil
            if lockedTargetId != nil {
                if outOfLockStartTime == nil {
                    outOfLockStartTime = timestamp
                } else if timestamp - (outOfLockStartTime ?? timestamp) >= unlockGraceDuration {
                    lockedTargetId = nil
                    lastLockedTarget = nil
                    outOfLockStartTime = nil
                    events.append(VisorEvent(type: .unlock, timestamp: timestamp))
                }
            }
        }

        return lockedTargetId.flatMap { id in targets.first(where: { $0.id == id }) }
    }

    private func findMagneticTarget(at point: CGPoint, in targets: [SemanticTarget], currentLockedId: String?) -> SemanticTarget? {
        if let currentId = currentLockedId,
           let current = targets.first(where: { $0.id == currentId }) {
            let expandedCurrent = current.cgRect.insetBy(dx: -42, dy: -36)
            if expandedCurrent.contains(point) {
                return current
            }
        }

        if let direct = targets.first(where: { $0.cgRect.contains(point) }) {
            return direct
        }

        var best: SemanticTarget?
        var bestScore: CGFloat = .greatestFiniteMagnitude
        for target in targets {
            let rect = target.cgRect
            let dist = distanceFromPoint(point, toRect: rect)
            guard dist <= snapRadius else { continue }
            let centerDist = hypot(point.x - rect.midX, point.y - rect.midY)
            let score = dist * 2.0 + centerDist * 0.35
            if score < bestScore {
                bestScore = score
                best = target
            }
        }
        return best
    }

    private func distanceFromPoint(_ p: CGPoint, toRect r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return hypot(dx, dy)
    }

    private func currentDwellProgress(timestamp: TimeInterval) -> Double {
        guard candidateTargetId != nil else { return 0 }
        return max(0, min(1, (timestamp - candidateStartTime) / dwellDuration))
    }

    private func updateBlinkClassifier(
        ear: Double,
        locked: SemanticTarget?,
        zone: FrictionZone,
        safeLocked: Bool,
        friction: Double,
        timestamp: TimeInterval,
        events: inout [VisorEvent]
    ) -> Double {
        let closeThreshold = currentCloseThreshold()
        let openThreshold = closeThreshold * 1.12

        if !eyeClosed {
            if ear < closeThreshold {
                eyeClosed = true
                blinkStartTime = timestamp
                longBlinkFiredThisClosure = false
                eyesClosedAbortFired = false
            }
            return 0
        }

        let closedDuration = timestamp - blinkStartTime
        let durationMs = Int((closedDuration * 1000).rounded())

        let charge: Double
        if closedDuration <= longBlinkChargeStart {
            charge = 0
        } else {
            charge = max(0, min(1, (closedDuration - longBlinkChargeStart) / (longBlinkCommitMin - longBlinkChargeStart)))
        }

        if !longBlinkFiredThisClosure && closedDuration >= longBlinkCommitMin && closedDuration < eyesClosedAbortMin {
            if let locked, timestamp - lastCommitTime >= commitCooldown {
                if safeLocked {
                    longBlinkFiredThisClosure = true
                    lastBlinkFeedback = BlinkFeedback(kind: .safeLockBlocked, durationMs: durationMs, timestamp: timestamp)
                } else {
                    longBlinkFiredThisClosure = true
                    lastCommitTime = timestamp
                    lastBlinkFeedback = BlinkFeedback(kind: .longCommit, durationMs: durationMs, timestamp: timestamp)
                    events.append(VisorEvent(
                        type: .commit,
                        targetId: locked.id,
                        label: locked.title,
                        bounds: locked.cgRect,
                        method: CommitMethod.longBlink.rawValue,
                        friction: friction,
                        zone: zone,
                        timestamp: timestamp
                    ))
                }
            }
        }

        if !eyesClosedAbortFired && closedDuration >= eyesClosedAbortMin {
            if timestamp - lastAbortTime >= abortCooldown {
                eyesClosedAbortFired = true
                lastAbortTime = timestamp
                lastBlinkFeedback = BlinkFeedback(kind: .extendedAbort, durationMs: durationMs, timestamp: timestamp)
                events.append(VisorEvent(
                    type: .abort,
                    targetId: locked?.id,
                    label: locked?.title,
                    bounds: locked?.cgRect,
                    reason: AbortReason.eyesClosed.rawValue,
                    friction: friction,
                    zone: zone,
                    timestamp: timestamp
                ))
            }
        }

        if ear > openThreshold {
            eyeClosed = false
            if !longBlinkFiredThisClosure && !eyesClosedAbortFired &&
                closedDuration >= minNaturalBlink && closedDuration <= maxNaturalBlink {
                if timestamp - lastShortBlinkEndTime <= doubleBlinkWindow &&
                    lastShortBlinkEndTime > 0 &&
                    timestamp - lastCommitTime >= commitCooldown {
                    if let locked {
                        if safeLocked {
                            lastShortBlinkEndTime = 0
                            lastBlinkFeedback = BlinkFeedback(kind: .safeLockBlocked, durationMs: durationMs, timestamp: timestamp)
                        } else {
                            lastCommitTime = timestamp
                            lastShortBlinkEndTime = 0
                            lastBlinkFeedback = BlinkFeedback(kind: .doubleCommit, durationMs: durationMs, timestamp: timestamp)
                            events.append(VisorEvent(
                                type: .commit,
                                targetId: locked.id,
                                label: locked.title,
                                bounds: locked.cgRect,
                                method: CommitMethod.doubleBlink.rawValue,
                                friction: friction,
                                zone: zone,
                                timestamp: timestamp
                            ))
                        }
                    } else {
                        lastShortBlinkEndTime = 0
                        lastBlinkFeedback = BlinkFeedback(kind: .shortIgnored, durationMs: durationMs, timestamp: timestamp)
                    }
                } else {
                    lastShortBlinkEndTime = timestamp
                    lastBlinkFeedback = BlinkFeedback(kind: .shortIgnored, durationMs: durationMs, timestamp: timestamp)
                }
            }
            return 0
        }

        return safeLocked ? 0 : charge
    }

    private func updateAbortSignals(
        sample: VisionFrameSample,
        locked: SemanticTarget?,
        timestamp: TimeInterval,
        events: inout [VisorEvent]
    ) {
        yawHistory.append((t: timestamp, yaw: sample.yaw))
        yawHistory.removeAll { timestamp - $0.t > shakeWindow }

        if yawHistory.count >= 6 && timestamp - lastAbortTime >= abortCooldown {
            var lastDirection = 0
            var reversals = 0
            var anchorYaw = yawHistory[0].yaw

            for entry in yawHistory.dropFirst() {
                let delta = entry.yaw - anchorYaw
                if delta > shakeYawThreshold {
                    if lastDirection == -1 { reversals += 1 }
                    lastDirection = 1
                    anchorYaw = entry.yaw
                } else if delta < -shakeYawThreshold {
                    if lastDirection == 1 { reversals += 1 }
                    lastDirection = -1
                    anchorYaw = entry.yaw
                }
            }

            if reversals >= 2 {
                lastAbortTime = timestamp
                yawHistory.removeAll()
                events.append(VisorEvent(
                    type: .abort,
                    targetId: locked?.id,
                    label: locked?.title,
                    bounds: locked?.cgRect,
                    reason: AbortReason.headShake.rawValue,
                    friction: smoothedFriction,
                    zone: zoneFor(friction: smoothedFriction),
                    timestamp: timestamp
                ))
                return
            }
        }

        if locked != nil && abs(sample.yaw) > lookAwayYawThreshold {
            if lookAwayStartTime == nil {
                lookAwayStartTime = timestamp
            } else if timestamp - (lookAwayStartTime ?? timestamp) >= lookAwayDuration &&
                timestamp - lastAbortTime >= abortCooldown {
                lastAbortTime = timestamp
                lookAwayStartTime = nil
                events.append(VisorEvent(
                    type: .abort,
                    targetId: locked?.id,
                    label: locked?.title,
                    bounds: locked?.cgRect,
                    reason: AbortReason.lookAway.rawValue,
                    friction: smoothedFriction,
                    zone: zoneFor(friction: smoothedFriction),
                    timestamp: timestamp
                ))
            }
        } else {
            lookAwayStartTime = nil
        }
    }

    private func updateFriction(
        sample: VisionFrameSample,
        gaze: CGPoint,
        timestamp: TimeInterval,
        events: inout [VisorEvent]
    ) -> (Double, String?) {
        gazeHistory.append((t: timestamp, pt: gaze))
        gazeHistory.removeAll { timestamp - $0.t > 0.9 }

        guard calibrationReady else {
            return (smoothedFriction, nil)
        }

        let browDrop = max(0.0, (baselineBrowRatio - sample.browHeightRatio) / max(0.02, baselineBrowRatio))
        let browScore = min(1.0, max(0.0, (browDrop - 0.06) / 0.20))

        let squintRatio = max(0.0, (baselineEAR - sample.averageEAR) / max(0.05, baselineEAR))
        let squintScore = (!eyeClosed && squintRatio > 0.09 && squintRatio < 0.30)
            ? min(1.0, (squintRatio - 0.09) / 0.16)
            : 0.0

        var pathLen: Double = 0
        if gazeHistory.count >= 4 {
            for i in 1..<gazeHistory.count {
                pathLen += hypot(
                    Double(gazeHistory[i].pt.x - gazeHistory[i - 1].pt.x),
                    Double(gazeHistory[i].pt.y - gazeHistory[i - 1].pt.y)
                )
            }
        }
        let dartScore = min(1.0, max(0.0, (pathLen - 260.0) / 850.0))

        let leanJump = max(0.0, (sample.faceWidth - baselineFaceWidth) / max(0.05, baselineFaceWidth))
        let leanScore = min(1.0, max(0.0, (leanJump - 0.05) / 0.16))

        let raw = min(1.0, max(browScore * 0.85, max(squintScore * 0.72, dartScore * 0.58 + leanScore * 0.65)))
        let alpha = raw > smoothedFriction ? 0.22 : 0.06
        smoothedFriction += (raw - smoothedFriction) * alpha

        var reason: String? = nil
        if browScore > 0.35 { reason = "brow_furrow" }
        else if squintScore > 0.35 { reason = "squint" }
        else if dartScore > 0.45 { reason = "gaze_dart" }
        else if leanScore > 0.35 { reason = "lean_in" }

        let zone = zoneFor(friction: smoothedFriction)
        let zoneChanged = (zone != lastZone)
        let bigShift = abs(smoothedFriction - lastEmittedFrictionValue) >= 0.18
        if (zoneChanged || bigShift) && timestamp - lastFrictionEventTime >= 0.28 {
            lastZone = zone
            lastEmittedFrictionValue = smoothedFriction
            lastFrictionEventTime = timestamp
            events.append(VisorEvent(
                type: .friction,
                reason: reason,
                friction: smoothedFriction,
                zone: zone,
                timestamp: timestamp
            ))
        }

        return (smoothedFriction, reason)
    }

    private func zoneFor(friction: Double) -> FrictionZone {
        if friction >= 0.74 { return .red }
        if friction >= 0.42 { return .amber }
        return .green
    }

    private func isSafeLocked(target: SemanticTarget?, zone: FrictionZone) -> Bool {
        if zone == .red { return true }
        if zone == .amber && (target?.destructive ?? false) { return true }
        return false
    }
}
