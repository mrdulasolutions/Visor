import Foundation
import CoreGraphics

func assertTrue(_ cond: Bool, _ msg: String) {
    if !cond {
        print("FAIL: \(msg)")
        exit(1)
    }
    print("PASS: \(msg)")
}

func makeSample(t: Double, yaw: Double = 0, pitch: Double = 0, ear: Double = 0.28, brow: Double = 0.125, fw: Double = 0.28) -> VisionFrameSample {
    VisionFrameSample(
        timestamp: t, faceDetected: true, yaw: yaw, pitch: pitch, roll: 0,
        leftEAR: ear, rightEAR: ear, pupilOffsetX: 0, pupilOffsetY: 0,
        browHeightRatio: brow, faceWidth: fw, previewPoints: [], previewBBox: .zero
    )
}

@main
struct VisorSelfTest {
    static func main() {
        let target = SemanticTarget(
            id: "t1", title: "Approve Diff", subtitle: "test", kind: "diff",
            destructive: false, bounds: SerializableRect(CGRect(x: 100, y: 100, width: 220, height: 140)), source: "flight_deck"
        )
        let riskyTarget = SemanticTarget(
            id: "t2", title: "Drop Table", subtitle: "risky", kind: "command",
            destructive: true, bounds: SerializableRect(CGRect(x: 420, y: 100, width: 220, height: 140)), source: "flight_deck"
        )

        let engine = SignalEngine()
        var t = 0.0
        var locked = false
        for _ in 0..<25 {
            t += 0.033
            let out = engine.process(sample: makeSample(t: t), predictedGaze: CGPoint(x: 200, y: 160), targets: [target, riskyTarget])
            if out.emittedEvents.contains(where: { $0.type == .lock && $0.targetId == "t1" }) { locked = true }
        }
        assertTrue(locked && engine.lockedTargetId == "t1", "Dwell locks onto target t1")

        var naturalCommit = false
        for _ in 0..<4 {
            t += 0.033
            let out = engine.process(sample: makeSample(t: t, ear: 0.11), predictedGaze: CGPoint(x: 200, y: 160), targets: [target, riskyTarget])
            if out.emittedEvents.contains(where: { $0.type == .commit }) { naturalCommit = true }
        }
        for _ in 0..<18 {
            t += 0.033
            let out = engine.process(sample: makeSample(t: t, ear: 0.28), predictedGaze: CGPoint(x: 200, y: 160), targets: [target, riskyTarget])
            if out.emittedEvents.contains(where: { $0.type == .commit }) { naturalCommit = true }
        }
        assertTrue(!naturalCommit, "Single natural blink ignored (no Midas Touch)")

        var longBlinkCommit = false
        for _ in 0..<12 {
            t += 0.033
            let out = engine.process(sample: makeSample(t: t, ear: 0.11), predictedGaze: CGPoint(x: 200, y: 160), targets: [target, riskyTarget])
            if out.emittedEvents.contains(where: { $0.type == .commit && $0.method == "long_blink" }) { longBlinkCommit = true }
        }
        for _ in 0..<30 {
            t += 0.033
            _ = engine.process(sample: makeSample(t: t, ear: 0.28), predictedGaze: CGPoint(x: 200, y: 160), targets: [target, riskyTarget])
        }
        assertTrue(longBlinkCommit, "Deliberate long blink emits COMMIT(long_blink)")

        var doubleBlinkCommit = false
        for _ in 0..<3 { t += 0.033; _ = engine.process(sample: makeSample(t: t, ear: 0.11), predictedGaze: CGPoint(x: 200, y: 160), targets: [target]) }
        for _ in 0..<4 { t += 0.033; _ = engine.process(sample: makeSample(t: t, ear: 0.28), predictedGaze: CGPoint(x: 200, y: 160), targets: [target]) }
        for _ in 0..<3 { t += 0.033; _ = engine.process(sample: makeSample(t: t, ear: 0.11), predictedGaze: CGPoint(x: 200, y: 160), targets: [target]) }
        for _ in 0..<5 {
            t += 0.033
            let out = engine.process(sample: makeSample(t: t, ear: 0.28), predictedGaze: CGPoint(x: 200, y: 160), targets: [target])
            if out.emittedEvents.contains(where: { $0.type == .commit && $0.method == "double_blink" }) { doubleBlinkCommit = true }
        }
        assertTrue(doubleBlinkCommit, "Double blink emits COMMIT(double_blink)")

        let yaws: [Double] = [0, 0.11, 0.14, 0.02, -0.12, -0.14, 0.0, 0.13]
        var shakeAborted = false
        for y in yaws {
            t += 0.05
            let out = engine.process(sample: makeSample(t: t, yaw: y), predictedGaze: CGPoint(x: 200, y: 160), targets: [target])
            if out.emittedEvents.contains(where: { $0.type == .abort && $0.reason == "head_shake" }) { shakeAborted = true }
        }
        assertTrue(shakeAborted, "Head shake emits ABORT(head_shake)")

        for _ in 0..<25 {
            t += 0.033
            _ = engine.process(sample: makeSample(t: t, brow: 0.125), predictedGaze: CGPoint(x: 520, y: 160), targets: [riskyTarget])
        }
        var sawSafeLock = false
        for _ in 0..<18 {
            t += 0.033
            let out = engine.process(sample: makeSample(t: t, brow: 0.088), predictedGaze: CGPoint(x: 520, y: 160), targets: [riskyTarget])
            if out.frictionZone != .green && out.blinkSafeLocked { sawSafeLock = true }
        }
        assertTrue(sawSafeLock, "Brow furrow elevates friction and safe-locks high-risk target")

        let cal = RidgeCalibrator()
        cal.addClickSample(features: [1, -0.2, 0.0, 0, 0], normalizedScreenPoint: CGPoint(x: 0.2, y: 0.5))
        cal.addClickSample(features: [1,  0.0, 0.0, 0, 0], normalizedScreenPoint: CGPoint(x: 0.5, y: 0.5))
        cal.addClickSample(features: [1,  0.2, 0.0, 0, 0], normalizedScreenPoint: CGPoint(x: 0.8, y: 0.5))
        cal.addClickSample(features: [1,  0.0, 0.2, 0, 0], normalizedScreenPoint: CGPoint(x: 0.5, y: 0.2))
        cal.addClickSample(features: [1,  0.0,-0.2, 0, 0], normalizedScreenPoint: CGPoint(x: 0.5, y: 0.8))
        let pred = cal.predict(features: [1, 0.15, 0.0, 0, 0], screenSize: CGSize(width: 1000, height: 1000))
        assertTrue(pred.x > 650 && pred.x < 850, "RidgeCalibrator interpolates horizontal gaze (\(Int(pred.x)) px)")

        let invCal = RidgeCalibrator()
        invCal.addExplicitCalibrationPoint(features: [1,  0.10, -0.08, 0, 0], normalizedScreenPoint: CGPoint(x: 0.25, y: 0.25), weight: 4)
        invCal.addExplicitCalibrationPoint(features: [1, -0.10, -0.08, 0, 0], normalizedScreenPoint: CGPoint(x: 0.75, y: 0.25), weight: 4)
        invCal.addExplicitCalibrationPoint(features: [1,  0.10,  0.08, 0, 0], normalizedScreenPoint: CGPoint(x: 0.25, y: 0.75), weight: 4)
        invCal.addExplicitCalibrationPoint(features: [1, -0.10,  0.08, 0, 0], normalizedScreenPoint: CGPoint(x: 0.75, y: 0.75), weight: 4)
        let tl = invCal.predict(features: [1,  0.10, -0.08, 0, 0], screenSize: CGSize(width: 1000, height: 800), timestamp: 1.0)
        var br = CGPoint.zero
        for i in 1...15 { br = invCal.predict(features: [1, -0.10, 0.08, 0, 0], screenSize: CGSize(width: 1000, height: 800), timestamp: 1.0 + Double(i) * 0.033) }
        assertTrue(tl.x < 350 && tl.y < 300, "Inverted camera 4-card calibration locks top-left (\(Int(tl.x)), \(Int(tl.y)))")
        assertTrue(br.x > 650 && br.y > 500, "Inverted camera 4-card calibration locks bottom-right (\(Int(br.x)), \(Int(br.y)))")

        print("ALL VISOR ENGINE TESTS PASSED")
    }
}
