import Foundation
import CoreGraphics

/// Lightweight One-Euro filter for silky-smooth pointer/reticle stabilization:
/// heavy smoothing while still, instant low-lag response on intentional moves.
public final class OneEuroFilter {
    private var minCutoff: Double
    private var beta: Double
    private var dCutoff: Double
    private var prevValue: Double?
    private var prevDeriv: Double = 0
    private var prevTime: TimeInterval?

    public init(minCutoff: Double = 0.62, beta: Double = 0.45, dCutoff: Double = 1.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.dCutoff = dCutoff
    }

    public func reset() {
        prevValue = nil
        prevDeriv = 0
        prevTime = nil
    }

    public func filter(value: Double, timestamp: TimeInterval) -> Double {
        guard let prevVal = prevValue, let prevT = prevTime else {
            prevValue = value
            prevTime = timestamp
            return value
        }
        let dt = max(1.0 / 120.0, min(0.25, timestamp - prevT))
        let deriv = (value - prevVal) / dt
        let aD = smoothingFactor(dt: dt, cutoff: dCutoff)
        let smoothedDeriv = aD * deriv + (1.0 - aD) * prevDeriv

        let cutoff = minCutoff + beta * abs(smoothedDeriv)
        let a = smoothingFactor(dt: dt, cutoff: cutoff)
        let result = a * value + (1.0 - a) * prevVal

        prevValue = result
        prevDeriv = smoothedDeriv
        prevTime = timestamp
        return result
    }

    private func smoothingFactor(dt: Double, cutoff: Double) -> Double {
        let tau = 1.0 / (2.0 * Double.pi * max(0.01, cutoff))
        return 1.0 / (1.0 + tau / dt)
    }
}

/// Self-calibrating Ridge Regression mapping biometric aim features to normalized screen (0..1, 0..1).
/// Persists calibration across launches with a versioned key so stale weights never load.
public final class RidgeCalibrator {
    public struct CalibrationSample {
        public let features: [Double]
        public let normalizedScreen: CGPoint
        public let timestamp: TimeInterval
    }

    private let maxSamples = 80
    public private(set) var samples: [CalibrationSample] = []

    /// Default false: pure geometric head-aim gives ~10x better stability than 12px RGB webcam pupil tracking.
    public var usePupilFeatures: Bool = false {
        didSet {
            if usePupilFeatures != oldValue {
                refit(useZeroPriorWhenRich: samples.count >= 4)
            }
        }
    }

    private let priorWX: [Double] = [0.5, 2.8, 0.0, 0.35, 0.0]
    private let priorWY: [Double] = [0.5, 0.0, -3.2, 0.0, -0.35]

    private var weightsX: [Double] = [0.5, 2.8, 0.0, 0.0, 0.0]
    private var weightsY: [Double] = [0.5, 0.0, -3.2, 0.0, 0.0]

    private let filterX = OneEuroFilter(minCutoff: 0.62, beta: 0.45, dCutoff: 1.0)
    private let filterY = OneEuroFilter(minCutoff: 0.62, beta: 0.45, dCutoff: 1.0)

    private let defaultsKey = "local.visor.calibration.v3"

    public private(set) var lastNormalizedPoint: CGPoint = CGPoint(x: 0.5, y: 0.5)

    public var sampleCount: Int { samples.count }

    public init() {}

    public func saveToDefaults() {
        struct StoredPayload: Codable {
            let samples: [[Double]]
            let targetsX: [Double]
            let targetsY: [Double]
            let weightsX: [Double]
            let weightsY: [Double]
        }
        let payload = StoredPayload(
            samples: samples.map(\.features),
            targetsX: samples.map { Double($0.normalizedScreen.x) },
            targetsY: samples.map { Double($0.normalizedScreen.y) },
            weightsX: weightsX,
            weightsY: weightsY
        )
        if let data = try? JSONEncoder().encode(payload) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    @discardableResult
    public func loadFromDefaults() -> Bool {
        struct StoredPayload: Codable {
            let samples: [[Double]]
            let targetsX: [Double]
            let targetsY: [Double]
            let weightsX: [Double]
            let weightsY: [Double]
        }
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let payload = try? JSONDecoder().decode(StoredPayload.self, from: data),
              payload.samples.count == payload.targetsX.count,
              payload.samples.count == payload.targetsY.count,
              payload.weightsX.count == 5,
              payload.weightsY.count == 5 else {
            return false
        }
        let now = Date().timeIntervalSince1970
        samples = zip(payload.samples, zip(payload.targetsX, payload.targetsY)).map { f, pt in
            CalibrationSample(features: paddedFeatures(f), normalizedScreen: CGPoint(x: pt.0, y: pt.1), timestamp: now)
        }
        weightsX = payload.weightsX
        weightsY = payload.weightsY
        if abs(weightsX[1]) > 18 || abs(weightsY[2]) > 22 || weightsX.contains(where: { !$0.isFinite }) || weightsY.contains(where: { !$0.isFinite }) {
            reset()
            return false
        }
        return !samples.isEmpty
    }

    public func recenter(features: [Double]) {
        guard features.count >= 3 else { return }
        let activeDim = usePupilFeatures ? 5 : 3
        let rawX = dot(weightsX, features, count: activeDim)
        let rawY = dot(weightsY, features, count: activeDim)
        weightsX[0] += (0.5 - rawX)
        weightsY[0] += (0.5 - rawY)
        filterX.reset()
        filterY.reset()
        lastNormalizedPoint = CGPoint(x: 0.5, y: 0.5)
    }

    public func reset() {
        samples.removeAll()
        weightsX = usePupilFeatures ? priorWX : [0.5, 2.8, 0.0, 0.0, 0.0]
        weightsY = usePupilFeatures ? priorWY : [0.5, 0.0, -3.2, 0.0, 0.0]
        filterX.reset()
        filterY.reset()
        lastNormalizedPoint = CGPoint(x: 0.5, y: 0.5)
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }

    public func addExplicitCalibrationPoint(features: [Double], normalizedScreenPoint: CGPoint, weight: Int = 4) {
        let f = paddedFeatures(features)
        let clamped = clampPoint(normalizedScreenPoint)
        let now = Date().timeIntervalSince1970
        for _ in 0..<max(1, weight) {
            samples.append(CalibrationSample(features: f, normalizedScreen: clamped, timestamp: now))
        }
        trimSamples()
        refit(useZeroPriorWhenRich: samples.count >= 4)
    }

    public func addClickSample(features: [Double], normalizedScreenPoint: CGPoint, timestamp: TimeInterval = Date().timeIntervalSince1970) {
        let f = paddedFeatures(features)
        let clamped = clampPoint(normalizedScreenPoint)
        samples.append(CalibrationSample(features: f, normalizedScreen: clamped, timestamp: timestamp))
        trimSamples()
        refit(useZeroPriorWhenRich: samples.count >= 8)
    }

    public func predict(features: [Double], screenSize: CGSize, timestamp: TimeInterval = Date().timeIntervalSince1970) -> CGPoint {
        guard features.count >= 3 else {
            return CGPoint(x: screenSize.width * 0.5, y: screenSize.height * 0.5)
        }
        let activeDim = usePupilFeatures ? min(5, features.count) : 3
        let rx = max(-0.04, min(1.04, dot(weightsX, features, count: activeDim)))
        let ry = max(-0.04, min(1.04, dot(weightsY, features, count: activeDim)))

        let sx = max(0.0, min(1.0, filterX.filter(value: rx, timestamp: timestamp)))
        let sy = max(0.0, min(1.0, filterY.filter(value: ry, timestamp: timestamp)))
        let normPt = CGPoint(x: sx, y: sy)
        lastNormalizedPoint = normPt
        return CGPoint(x: normPt.x * screenSize.width, y: normPt.y * screenSize.height)
    }

    private func paddedFeatures(_ features: [Double]) -> [Double] {
        var out = Array(repeating: 0.0, count: 5)
        out[0] = 1.0
        for i in 0..<min(5, features.count) { out[i] = features[i] }
        return out
    }

    private func clampPoint(_ pt: CGPoint) -> CGPoint {
        CGPoint(x: max(0.0, min(1.0, pt.x)), y: max(0.0, min(1.0, pt.y)))
    }

    private func trimSamples() {
        if samples.count > maxSamples {
            samples.removeFirst(samples.count - maxSamples)
        }
    }

    private func refit(useZeroPriorWhenRich: Bool = false) {
        guard samples.count >= 3 else { return }

        let activeDim = usePupilFeatures ? 5 : 3
        let lambda = usePupilFeatures ? [0.001, 0.04, 0.04, 2.2, 2.2] : [0.001, 0.04, 0.04]

        var ata = Array(repeating: Array(repeating: 0.0, count: activeDim), count: activeDim)
        var atx = Array(repeating: 0.0, count: activeDim)
        var aty = Array(repeating: 0.0, count: activeDim)

        for sample in samples {
            let f = sample.features
            let tx = Double(sample.normalizedScreen.x)
            let ty = Double(sample.normalizedScreen.y)
            for i in 0..<activeDim {
                atx[i] += f[i] * tx
                aty[i] += f[i] * ty
                for j in 0..<activeDim {
                    ata[i][j] += f[i] * f[j]
                }
            }
        }

        let targetPriorX: [Double] = useZeroPriorWhenRich ? [0.5, 0.0, 0.0, 0.0, 0.0] : priorWX
        let targetPriorY: [Double] = useZeroPriorWhenRich ? [0.5, 0.0, 0.0, 0.0, 0.0] : priorWY
        let strength = useZeroPriorWhenRich ? 0.25 : 1.4

        for i in 0..<activeDim {
            let reg = lambda[i] * strength
            ata[i][i] += reg
            atx[i] += reg * targetPriorX[i]
            aty[i] += reg * targetPriorY[i]
        }

        if let wx = solveLinear(ata, atx), let wy = solveLinear(ata, aty) {
            var fullX = Array(repeating: 0.0, count: 5)
            var fullY = Array(repeating: 0.0, count: 5)
            for i in 0..<activeDim {
                fullX[i] = wx[i]
                fullY[i] = wy[i]
            }
            weightsX = fullX
            weightsY = fullY
        }
    }

    private func dot(_ a: [Double], _ b: [Double], count: Int) -> Double {
        var s = 0.0
        for i in 0..<min(count, min(a.count, b.count)) { s += a[i] * b[i] }
        return s
    }

    private func solveLinear(_ matrix: [[Double]], _ rhs: [Double]) -> [Double]? {
        let n = rhs.count
        var a = matrix
        var b = rhs

        for i in 0..<n {
            var pivotRow = i
            var maxVal = abs(a[i][i])
            for r in (i + 1)..<n {
                if abs(a[r][i]) > maxVal {
                    maxVal = abs(a[r][i])
                    pivotRow = r
                }
            }
            guard maxVal > 1e-9 else { return nil }
            if pivotRow != i {
                a.swapAt(i, pivotRow)
                b.swapAt(i, pivotRow)
            }

            let diag = a[i][i]
            for c in i..<n { a[i][c] /= diag }
            b[i] /= diag

            for r in 0..<n where r != i {
                let factor = a[r][i]
                for c in i..<n { a[r][c] -= factor * a[i][c] }
                b[r] -= factor * b[i]
            }
        }
        return b
    }
}
