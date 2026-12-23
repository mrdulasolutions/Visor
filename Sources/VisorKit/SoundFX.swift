import AppKit
import AVFoundation

/// Procedural acoustic earcon engine designed for calm, spatial, non-cringe futuristic feedback.
public final class SoundFX: @unchecked Sendable {
    public static let shared = SoundFX()

    private let engine = AVAudioEngine()
    private let sampleRate: Double = 48_000
    private let queue = DispatchQueue(label: "com.visor.audio")
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayerIndex = 0
    private var isStarted = false

    private var lockBuffer: AVAudioPCMBuffer?
    private var commitBuffer: AVAudioPCMBuffer?
    private var abortBuffer: AVAudioPCMBuffer?
    private var amberBuffer: AVAudioPCMBuffer?
    private var redBuffer: AVAudioPCMBuffer?
    private var calStepBuffers: [AVAudioPCMBuffer] = []
    private var calDoneBuffer: AVAudioPCMBuffer?

    private init() {
        setupEngine()
        synthesizeAllBuffers()
    }

    public static func playLock(enabled: Bool, pan: Float = 0) {
        guard enabled else { return }
        DispatchQueue.main.async {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        shared.play(shared.lockBuffer, volume: 0.24, pan: pan)
    }

    public static func playCommit(enabled: Bool, pan: Float = 0) {
        guard enabled else { return }
        DispatchQueue.main.async {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        shared.play(shared.commitBuffer, volume: 0.30, pan: pan)
    }

    public static func playAbort(enabled: Bool, pan: Float = 0) {
        guard enabled else { return }
        DispatchQueue.main.async {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
        shared.play(shared.abortBuffer, volume: 0.26, pan: pan)
    }

    public static func playFriction(enabled: Bool, zone: FrictionZone) {
        guard enabled else { return }
        switch zone {
        case .amber: shared.play(shared.amberBuffer, volume: 0.16, pan: 0)
        case .red:   shared.play(shared.redBuffer, volume: 0.20, pan: 0)
        case .green: break
        }
    }

    public static func playCalibrateStep(enabled: Bool, stepIndex: Int, pan: Float = 0) {
        guard enabled else { return }
        let idx = max(0, min(shared.calStepBuffers.count - 1, stepIndex))
        shared.play(shared.calStepBuffers[idx], volume: 0.22, pan: pan)
    }

    public static func playCalibrateDone(enabled: Bool) {
        guard enabled else { return }
        shared.play(shared.calDoneBuffer, volume: 0.26, pan: 0)
    }

    private func setupEngine() {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        for _ in 0..<4 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
        engine.mainMixerNode.outputVolume = 1.0
        do {
            try engine.start()
            isStarted = true
        } catch {
            isStarted = false
        }
    }

    private func play(_ buffer: AVAudioPCMBuffer?, volume: Float, pan: Float) {
        guard let buffer else { return }
        queue.async { [weak self] in
            guard let self else { return }
            if !self.isStarted {
                try? self.engine.start()
                self.isStarted = self.engine.isRunning
            }
            guard self.isStarted, !self.players.isEmpty else { return }
            let player = self.players[self.nextPlayerIndex % self.players.count]
            self.nextPlayerIndex += 1
            player.volume = volume
            player.pan = max(-0.48, min(0.48, pan))
            player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
            if !player.isPlaying {
                player.play()
            }
        }
    }

    private func synthesizeAllBuffers() {
        lockBuffer = render(duration: 0.068) { t, _ in
            let bodyFreq = 195.0 - 58.0 * min(1.0, t / 0.032)
            let body = sin(2.0 * .pi * bodyFreq * t) * exp(-t * 78.0) * 0.72
            let glass = sin(2.0 * .pi * 590.0 * t) * exp(-t * 105.0) * 0.20
            return (body + glass) * smoothAttack(t: t, attack: 0.004)
        }

        commitBuffer = render(duration: 0.34) { t, _ in
            let thumpFreq = 148.0 - 52.0 * min(1.0, t / 0.045)
            let thump = sin(2.0 * .pi * thumpFreq * t) * exp(-t * 36.0) * 0.42
            let g4 = sin(2.0 * .pi * 392.0 * t) * exp(-t * 10.5) * 0.38 * smoothAttack(t: t, attack: 0.009)
            let t2 = max(0.0, t - 0.032)
            let d5 = t >= 0.032 ? sin(2.0 * .pi * 587.33 * t2) * smoothAttack(t: t2, attack: 0.014) * exp(-t2 * 9.5) * 0.28 : 0.0
            let g3 = sin(2.0 * .pi * 196.0 * t) * exp(-t * 8.5) * 0.20 * smoothAttack(t: t, attack: 0.012)
            return thump + g4 + d5 + g3
        }

        abortBuffer = render(duration: 0.22) { t, _ in
            let p1 = sin(2.0 * .pi * 238.0 * t) * exp(-t * 28.0) * smoothAttack(t: t, attack: 0.008) * 0.55
            let t2 = max(0.0, t - 0.075)
            let p2 = t >= 0.075 ? sin(2.0 * .pi * 176.0 * t2) * exp(-t2 * 22.0) * smoothAttack(t: t2, attack: 0.009) * 0.50 : 0.0
            return p1 + p2
        }

        amberBuffer = render(duration: 0.19) { t, _ in
            let env = smoothAttack(t: t, attack: 0.020) * exp(-t * 14.0)
            return (sin(2.0 * .pi * 261.63 * t) * 0.45 + sin(2.0 * .pi * 392.0 * t) * 0.12) * env
        }
        redBuffer = render(duration: 0.22) { t, _ in
            let env = smoothAttack(t: t, attack: 0.018) * exp(-t * 12.0)
            return (sin(2.0 * .pi * 207.65 * t) * 0.55 + sin(2.0 * .pi * 311.13 * t) * 0.15) * env
        }

        let notes: [Double] = [293.66, 329.63, 392.00, 440.00]
        calStepBuffers = notes.map { freq in
            render(duration: 0.14) { t, _ in
                let env = smoothAttack(t: t, attack: 0.006) * exp(-t * 24.0)
                return (sin(2.0 * .pi * freq * t) * 0.55 + sin(2.0 * .pi * freq * 2.0 * t) * 0.12 * exp(-t * 40.0)) * env
            }
        }

        calDoneBuffer = render(duration: 0.52) { t, _ in
            let n1 = sin(2.0 * .pi * 293.66 * t) * smoothAttack(t: t, attack: 0.012) * exp(-t * 6.5) * 0.34
            let t2 = max(0.0, t - 0.045)
            let n2 = t >= 0.045 ? sin(2.0 * .pi * 440.00 * t2) * smoothAttack(t: t2, attack: 0.014) * exp(-t2 * 6.0) * 0.26 : 0.0
            let t3 = max(0.0, t - 0.095)
            let n3 = t >= 0.095 ? sin(2.0 * .pi * 587.33 * t3) * smoothAttack(t: t3, attack: 0.018) * exp(-t3 * 5.2) * 0.20 : 0.0
            return n1 + n2 + n3
        }
    }

    private func smoothAttack(t: Double, attack: Double) -> Double {
        guard t < attack else { return 1.0 }
        return 0.5 * (1.0 - cos(.pi * max(0.0, t) / attack))
    }

    private func render(duration: Double, sample: (Double, Double) -> Double) -> AVAudioPCMBuffer {
        let frameCount = AVAudioFrameCount(max(1, Int(duration * sampleRate)))
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount

        guard let left = buffer.floatChannelData?[0],
              let right = buffer.floatChannelData?[1] else { return buffer }

        let lpAlpha = 0.28
        var prevL = 0.0
        var prevR = 0.0

        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            let raw = sample(t, duration)
            let tailFade = t > duration - 0.012 ? max(0.0, (duration - t) / 0.012) : 1.0
            let vL = prevL + (raw - prevL) * lpAlpha
            let vR = prevR + (raw - prevR) * lpAlpha
            prevL = vL
            prevR = vR
            left[i] = Float(max(-0.95, min(0.95, vL * tailFade)))
            right[i] = Float(max(-0.95, min(0.95, vR * tailFade)))
        }
        return buffer
    }
}
