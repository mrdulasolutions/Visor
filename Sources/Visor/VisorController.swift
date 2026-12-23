import Foundation
import AppKit
import SwiftUI
import Combine
import VisorKit

@MainActor
final class VisorController: ObservableObject {
    // User-facing toggles
    @Published var hudOverlayEnabled: Bool = true {
        didSet { onOverlayVisibilityChanged?(hudOverlayEnabled) }
    }
    @Published var cameraEnabled: Bool = true
    @Published var pointerFallbackEnabled: Bool = false
    @Published var useEyeFusion: Bool = false {
        didSet { calibrator.usePupilFeatures = useEyeFusion }
    }
    @Published var showWireframePreview: Bool = true
    @Published var showRawGazeDot: Bool = false
    @Published var normalizedGazePoint: CGPoint = CGPoint(x: 0.5, y: 0.5)
    @Published var soundEnabled: Bool = true
    @Published var accessibilitySnapEnabled: Bool = false
    @Published var axPressOnCommitEnabled: Bool = false
    @Published var blinkSensitivity: BlinkSensitivity = .balanced {
        didSet { signalEngine.blinkSensitivity = blinkSensitivity }
    }

    // Live telemetry
    @Published var cameraStatusText: String = "Starting camera…"
    @Published var cameraRunning: Bool = false
    @Published var faceDetected: Bool = false
    @Published var currentFPS: Double = 0
    @Published var liveYaw: Double = 0
    @Published var livePitch: Double = 0
    @Published var averageEAR: Double = 0.28
    @Published var blinkThreshold: Double = 0.20
    @Published var baselineEAR: Double = 0.28
    @Published var blinkFeedback: BlinkFeedback?
    @Published var blinkCharge: Double = 0
    @Published var isEyeClosed: Bool = false
    @Published var gazePoint: CGPoint = CGPoint(x: 720, y: 450)
    @Published var dwellCandidateId: String?
    @Published var dwellProgress: Double = 0
    @Published var lockedTarget: SemanticTarget?
    @Published var friction: Double = 0.08
    @Published var frictionZone: FrictionZone = .green
    @Published var frictionReason: String?
    @Published var blinkSafeLocked: Bool = false
    @Published var calibratedSamples: Int = 0
    @Published var previewPoints: [CGPoint] = []
    @Published var previewBBox: CGRect = .zero
    @Published var activePulse: HUDPulse?
    @Published var recentEvents: [VisorEvent] = []
    @Published var externalTargetsCount: Int = 0

    // Guided 4-card Quick Calibrate flow (nil when inactive; 0..3 when calibrating)
    @Published var calibrationStepIndex: Int? = nil
    @Published var calibrationMessage: String? = nil
    @Published var autoRunCards: Bool = false

    // Flight Deck interactive agent proposal cards
    @Published var cards: [AgentProposalCard] = []

    // Internal coordination
    var onOverlayVisibilityChanged: ((Bool) -> Void)?
    weak var flightDeckWindow: NSWindow? {
        didSet { attachWindowMoveObservers() }
    }

    private let calibrator = RidgeCalibrator()
    private let signalEngine = SignalEngine()
    private let cameraTracker = CameraVisionTracker()
    private let axSnapper = AccessibilitySnapper()
    private let eventServer = VisorEventServer(port: 47777)

    private var lastSample: VisionFrameSample?
    private var recentFeatureBuffer: [[Double]] = []
    private let maxRecentFeatures = 8
    private var cardLocalRects: [String: CGRect] = [:]
    private var cardScreenTargets: [String: SemanticTarget] = [:]
    private var externalTargets: [SemanticTarget] = []
    private var axTargets: [SemanticTarget] = []
    private var tickTimer: Timer?
    private var axScanTimer: Timer?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var windowMoveObserver: Any?
    private var windowResizeObserver: Any?
    private var isDeckVisible: Bool = true

    private var activeDisplayScreen: NSScreen {
        if isDeckVisible, let deckScreen = flightDeckWindow?.screen {
            return deckScreen
        }
        let mouse = NSEvent.mouseLocation
        if let mouseScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            return mouseScreen
        }
        return NSScreen.main ?? NSScreen.screens.first!
    }

    private var screenSize: CGSize {
        activeDisplayScreen.frame.size
    }

    var onActiveScreenChanged: ((NSScreen) -> Void)?

    init() {
        resetDeck()
        if calibrator.loadFromDefaults() {
            calibratedSamples = calibrator.sampleCount
            calibrationMessage = "Restored saved calibration (\(calibratedSamples) pts). Look at any card to lock, or recalibrate anytime."
        }
        signalEngine.blinkSensitivity = blinkSensitivity
        setupEventServer()
        setupCameraCallbacks()
        setupMonitors()
        startTimers()
    }

    func start() {
        eventServer.start()
        if cameraEnabled {
            cameraTracker.start()
        }
    }

    func shutdown() {
        tickTimer?.invalidate()
        axScanTimer?.invalidate()
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m) }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m) }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m) }
        if let o = windowMoveObserver { NotificationCenter.default.removeObserver(o) }
        if let o = windowResizeObserver { NotificationCenter.default.removeObserver(o) }
        cameraTracker.stop()
        eventServer.stop()
    }

    private func attachWindowMoveObservers() {
        if let o = windowMoveObserver { NotificationCenter.default.removeObserver(o) }
        if let o = windowResizeObserver { NotificationCenter.default.removeObserver(o) }
        guard let window = flightDeckWindow else { return }

        windowMoveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reprojectAllCardTargets() }
        }
        windowResizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reprojectAllCardTargets() }
        }
    }

    // MARK: - 4-Card Quick Calibrate

    var calibrationTargetCardId: String? {
        guard let idx = calibrationStepIndex, idx >= 0, idx < cards.count else { return nil }
        return cards[idx].id
    }

    func startQuickCalibrate() {
        // Ensure all 4 cards are pending so calibration covers all 4 corners cleanly.
        if cards.contains(where: { $0.status != .pending }) {
            resetDeck()
        }
        pointerFallbackEnabled = false
        calibrator.reset()
        calibratedSamples = 0
        signalEngine.resetTransientState()
        lockedTarget = nil
        calibrationStepIndex = 0
        calibrationMessage = "Step 1/4: Turn your chin slightly toward the glowing dot, then press SPACE."
        reprojectAllCardTargets()
    }

    func cancelQuickCalibrate() {
        calibrationStepIndex = nil
        calibrationMessage = nil
    }

    func captureCalibrationStep(forCardId tappedId: String? = nil) {
        guard let stepIdx = calibrationStepIndex, stepIdx < cards.count else { return }
        let card = cards[stepIdx]
        if let tappedId, tappedId != card.id { return }
        guard let sample = lastSample, sample.faceDetected else {
            calibrationMessage = "No face detected — center yourself in front of the webcam and retry."
            return
        }
        reprojectAllCardTargets()
        guard let target = cardScreenTargets[card.id] else { return }

        let primaryWidth = NSScreen.screens.first?.frame.width ?? screenSize.width
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screenSize.height
        let normCenter = CGPoint(
            x: target.cgRect.midX / max(1, primaryWidth),
            y: target.cgRect.midY / max(1, primaryHeight)
        )
        // Average the last ~8 frames (~0.25s) so single-frame jitter never poisons calibration!
        let avgFeatures = averagedRecentFeatures() ?? sample.featureVector
        calibrator.addExplicitCalibrationPoint(features: avgFeatures, normalizedScreenPoint: normCenter, weight: 4)
        calibratedSamples = calibrator.sampleCount
        calibrator.saveToDefaults()

        let spatialPan = pan(for: target.cgRect)
        if stepIdx + 1 < cards.count {
            SoundFX.playCalibrateStep(enabled: soundEnabled, stepIndex: stepIdx, pan: spatialPan)
            let nextIdx = stepIdx + 1
            calibrationStepIndex = nextIdx
            calibrationMessage = "Step \(nextIdx + 1) of 4 · Turn your chin toward the glowing ring, then press Space."
        } else {
            SoundFX.playCalibrateDone(enabled: soundEnabled)
            calibrationStepIndex = nil
            let yaws = calibrator.samples.map { $0.features[1] }
            let pitches = calibrator.samples.map { $0.features[2] }
            let yawSpan = (yaws.max() ?? 0) - (yaws.min() ?? 0)
            let pitchSpan = (pitches.max() ?? 0) - (pitches.min() ?? 0)
            if yawSpan < 0.045 || pitchSpan < 0.035 {
                calibrationMessage = "Small head range detected — try recalibrating with a clearer chin turn."
            } else {
                calibrationMessage = "Calibrated. Glide between cards — slow-blink to approve."
            }
            signalEngine.resetTransientState()
        }
    }

    func setDeckVisible(_ visible: Bool) {
        isDeckVisible = visible
        if !visible {
            cardScreenTargets.removeAll()
        }
    }

    func toggleCamera() {
        cameraEnabled.toggle()
        if cameraEnabled {
            cameraTracker.start()
        } else {
            cameraTracker.stop()
            cameraRunning = false
            faceDetected = false
            cameraStatusText = "Camera paused — pointer mode active"
            pointerFallbackEnabled = true
        }
    }

    func recenterGaze() {
        if let features = lastSample?.featureVector {
            calibrator.recenter(features: features)
        }
        signalEngine.resetTransientState()
    }

    func resetCalibration() {
        calibrator.reset()
        calibratedSamples = 0
        signalEngine.resetTransientState()
    }

    func updateCardFrame(id: String, localRect: CGRect, card: AgentProposalCard) {
        cardLocalRects[id] = localRect
        projectCardTarget(id: id, localRect: localRect, card: card)
    }

    func reprojectAllCardTargets() {
        for card in cards {
            if let localRect = cardLocalRects[card.id] {
                projectCardTarget(id: card.id, localRect: localRect, card: card)
            }
        }
    }

    private func projectCardTarget(id: String, localRect: CGRect, card: AgentProposalCard) {
        guard isDeckVisible, let window = flightDeckWindow, window.isVisible else { return }
        guard localRect.width > 10, localRect.height > 10 else { return }
        let display = activeDisplayScreen
        onActiveScreenChanged?(display)
        let contentRect = window.contentRect(forFrameRect: window.frame)
        let screenRect = CGRect(
            x: contentRect.minX - display.frame.minX + localRect.minX,
            y: display.frame.maxY - contentRect.maxY + localRect.minY,
            width: localRect.width,
            height: localRect.height
        )
        cardScreenTargets[id] = SemanticTarget(
            id: card.id,
            title: card.title,
            subtitle: card.subtitle,
            kind: card.kind,
            destructive: card.destructive,
            bounds: SerializableRect(screenRect),
            source: "flight_deck"
        )
    }

    func removeMissingCardTargets(keeping ids: Set<String>) {
        cardScreenTargets = cardScreenTargets.filter { ids.contains($0.key) }
    }

    func resetDeck() {
        cards = [
            AgentProposalCard(
                id: "card-refactor",
                title: "Apply Refactor Diff",
                subtitle: "auth/session.swift · +18 / -9 lines",
                kind: "diff",
                detail: "Collapse duplicate token refresh retry loop into single async helper.",
                destructive: false,
                progress: 0.14,
                durationSeconds: 18
            ),
            AgentProposalCard(
                id: "card-migration",
                title: "Run DB Migration",
                subtitle: "prod-replica · drop legacy_sessions",
                kind: "command",
                detail: "psql -c \"ALTER TABLE sessions DROP COLUMN legacy_token;\"",
                destructive: true,
                progress: 0.08,
                durationSeconds: 22
            ),
            AgentProposalCard(
                id: "card-email",
                title: "Send Follow-up Note",
                subtitle: "To: Maya Chen · Re: Prototype review",
                kind: "email",
                detail: "Tightened the draft to 3 lines and attached the latency trace.",
                destructive: false,
                progress: 0.10,
                durationSeconds: 20
            ),
            AgentProposalCard(
                id: "card-tabs",
                title: "Archive 14 Idle Tabs",
                subtitle: "Browser · untouched > 4 hours",
                kind: "browser",
                detail: "Moves stale docs & PR tabs into a single recoverable group.",
                destructive: false,
                progress: 0.05,
                durationSeconds: 24
            )
        ]
        cardScreenTargets.removeAll()
        signalEngine.resetTransientState()
        lockedTarget = nil
    }

        // Manual simulation helpers (for testing without blinking or when camera is off)
    func simulateCommit() {
        // If calibrating, Space captures the active calibration step!
        if calibrationStepIndex != nil {
            captureCalibrationStep()
            return
        }
        guard let target = lockedTarget ?? currentTargets().first else { return }
        if blinkSafeLocked && target.destructive { return }
        let event = VisorEvent(
            type: .commit,
            targetId: target.id,
            label: target.title,
            bounds: target.cgRect,
            method: CommitMethod.manual.rawValue,
            friction: friction,
            zone: frictionZone
        )
        handleEmittedEvent(event)
    }

    func simulateAbort() {
        let target = lockedTarget
        let event = VisorEvent(
            type: .abort,
            targetId: target?.id,
            label: target?.title,
            bounds: target?.cgRect,
            reason: AbortReason.manual.rawValue,
            friction: friction,
            zone: frictionZone
        )
        handleEmittedEvent(event)
    }

    func cycleLockTarget(direction: Int) {
        let targets = currentTargets()
        guard !targets.isEmpty else { return }
        let currentIndex = lockedTarget.flatMap { cur in targets.firstIndex(where: { $0.id == cur.id }) } ?? -1
        let nextIndex = (currentIndex + direction + targets.count) % targets.count
        let next = targets[nextIndex]
        lockedTarget = next
        let event = VisorEvent(
            type: .lock,
            targetId: next.id,
            label: next.title,
            bounds: next.cgRect,
            friction: friction,
            zone: frictionZone
        )
        handleEmittedEvent(event)
    }

    func simulateFrictionBurst(zone: FrictionZone) {
        switch zone {
        case .green:
            friction = 0.12
            frictionZone = .green
            frictionReason = nil
        case .amber:
            friction = 0.58
            frictionZone = .amber
            frictionReason = "simulated_hesitation"
        case .red:
            friction = 0.88
            frictionZone = .red
            frictionReason = "simulated_stop"
        }
        blinkSafeLocked = (frictionZone == .red) || (frictionZone == .amber && (lockedTarget?.destructive ?? false))
        handleEmittedEvent(VisorEvent(type: .friction, reason: frictionReason, friction: friction, zone: frictionZone))
    }

    // MARK: - Private Setup

    private func setupEventServer() {
        syncServerStatus()
        eventServer.onTargetsUpdated = { [weak self] targets in
            Task { @MainActor [weak self] in
                self?.externalTargets = targets
                self?.externalTargetsCount = targets.count
            }
        }
    }

    private func syncServerStatus() {
        eventServer.updateStatus(VisorStatusPayload(
            running: true,
            cameraActive: cameraRunning,
            faceDetected: faceDetected,
            lockedTargetId: lockedTarget?.id,
            lockedTargetLabel: lockedTarget?.title,
            friction: friction,
            zone: frictionZone,
            calibratedSamples: calibratedSamples,
            fps: currentFPS,
            pointerFallback: pointerFallbackEnabled
        ))
    }

    private func setupCameraCallbacks() {
        cameraTracker.onStatusChange = { [weak self] active, message in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.cameraRunning = active
                self.cameraStatusText = message
                if !active && !self.cameraEnabled {
                    self.pointerFallbackEnabled = true
                }
            }
        }

        cameraTracker.onFrame = { [weak self] sample in
            let fps = self?.cameraTracker.currentFPS ?? 0
            Task { @MainActor [weak self] in
                self?.handleCameraFrame(sample, fps: fps)
            }
        }
    }

    private func setupMonitors() {
        // Implicit calibration: silently pair every natural mouse click with current gaze features.
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            let loc = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.recordImplicitClick(appKitMouseLocation: loc)
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            let loc = NSEvent.mouseLocation
            self?.recordImplicitClick(appKitMouseLocation: loc)
            return event
        }
    }

    private func startTimers() {
        // 20 Hz UI/card execution loop (also drives pointer fallback mode seamlessly).
        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickSimulationAndFallback()
            }
        }

        // Optional Accessibility target scanning at ~2 Hz when Flight Deck is unfocused.
        axScanTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAccessibilityTargetsIfNeeded()
            }
        }
    }

    private func recordImplicitClick(appKitMouseLocation: CGPoint) {
        guard let sample = lastSample, sample.faceDetected else { return }
        let display = activeDisplayScreen.frame
        let norm = CGPoint(
            x: (appKitMouseLocation.x - display.minX) / max(1, display.width),
            y: (display.maxY - appKitMouseLocation.y) / max(1, display.height)
        )
        calibrator.addClickSample(features: sample.featureVector, normalizedScreenPoint: norm)
        calibratedSamples = calibrator.sampleCount
    }

    private func currentTargets() -> [SemanticTarget] {
        var targets: [SemanticTarget] = []
        if !externalTargets.isEmpty {
            targets.append(contentsOf: externalTargets)
        }
        if isDeckVisible {
            let pendingIds = Set(cards.filter { $0.status == .pending }.map(\.id))
            for id in pendingIds {
                if let target = cardScreenTargets[id] {
                    targets.append(target)
                }
            }
        } else if accessibilitySnapEnabled {
            targets.append(contentsOf: axTargets)
        }
        return targets
    }

    private func averagedRecentFeatures() -> [Double]? {
        guard !recentFeatureBuffer.isEmpty else { return nil }
        var sum = Array(repeating: 0.0, count: 5)
        for vec in recentFeatureBuffer {
            for i in 0..<min(5, vec.count) { sum[i] += vec[i] }
        }
        let n = Double(recentFeatureBuffer.count)
        return sum.map { $0 / n }
    }

    private func handleCameraFrame(_ sample: VisionFrameSample, fps: Double) {
        lastSample = sample
        currentFPS = fps
        faceDetected = sample.faceDetected
        previewPoints = sample.previewPoints
        previewBBox = sample.previewBBox
        if sample.faceDetected {
            averageEAR = sample.averageEAR
            liveYaw = sample.yaw
            livePitch = sample.pitch
            recentFeatureBuffer.append(sample.featureVector)
            if recentFeatureBuffer.count > maxRecentFeatures {
                recentFeatureBuffer.removeFirst(recentFeatureBuffer.count - maxRecentFeatures)
            }
        }

        guard cameraEnabled else { return }

        // Keep card coordinates fresh even if the user moved the window
        if isDeckVisible {
            reprojectAllCardTargets()
        }

        let predicted = calibrator.predict(features: sample.featureVector, screenSize: screenSize, timestamp: sample.timestamp)
        normalizedGazePoint = calibrator.lastNormalizedPoint
        let pointerOverride = pointerFallbackEnabled ? currentTopLeftPointerLocation() : nil

        // During 4-card Quick Calibrate, keep updating aim dot without locking/committing cards.
        if calibrationStepIndex != nil {
            gazePoint = predicted
            lockedTarget = nil
            dwellCandidateId = nil
            dwellProgress = 0
            return
        }

        let output = signalEngine.process(
            sample: sample,
            predictedGaze: predicted,
            targets: currentTargets(),
            externalPointerFallbackPoint: pointerOverride
        )
        applyEngineOutput(output)
    }

    private func tickSimulationAndFallback() {
        // 1. Keep screen projections aligned if window moved
        if isDeckVisible {
            reprojectAllCardTargets()
        }

        // 2. In pointer-fallback or camera-off mode, keep Dwell Lock silky smooth.
        if (pointerFallbackEnabled || !cameraRunning) && calibrationStepIndex == nil {
            let ptr = currentTopLeftPointerLocation()
            let output = signalEngine.updateWithPointer(
                pointerPoint: ptr,
                targets: currentTargets(),
                timestamp: Date().timeIntervalSince1970
            )
            applyEngineOutput(output, keepSimulatedFriction: true)
        }

        // 3. Advance autonomous agent proposal progress bars (when Auto-Run is enabled):
        if autoRunCards && calibrationStepIndex == nil {
            let speedMultiplier: Double
            switch frictionZone {
            case .green: speedMultiplier = 1.0
            case .amber: speedMultiplier = 0.22
            case .red: speedMultiplier = 0.0
            }

            let dt = 0.05
            for i in cards.indices where cards[i].status == .pending {
                let cardMult = (cards[i].destructive && frictionZone == .amber) ? 0.05 : speedMultiplier
                cards[i].progress = min(1.0, cards[i].progress + (dt / cards[i].durationSeconds) * cardMult)
                if cards[i].progress >= 1.0 {
                    cards[i].progress = 0.08
                }
            }
        }

        // Clear stale pulse animations
        if let pulse = activePulse, Date().timeIntervalSince1970 - pulse.timestamp > 0.65 {
            activePulse = nil
        }

        syncServerStatus()
    }

    private func refreshAccessibilityTargetsIfNeeded() {
        guard accessibilitySnapEnabled, !isDeckVisible else {
            if !axTargets.isEmpty { axTargets.removeAll() }
            return
        }
        axTargets = axSnapper.scanFrontmostAppTargets()
    }

    private func currentTopLeftPointerLocation() -> CGPoint {
        let loc = NSEvent.mouseLocation
        let display = activeDisplayScreen.frame
        return CGPoint(x: loc.x - display.minX, y: display.maxY - loc.y)
    }

    private func applyEngineOutput(_ output: SignalEngineOutput, keepSimulatedFriction: Bool = false) {
        gazePoint = output.gazePoint
        dwellCandidateId = output.dwellCandidateId
        dwellProgress = output.dwellProgress
        lockedTarget = output.lockedTarget
        blinkCharge = output.blinkCharge
        isEyeClosed = output.isEyeClosed
        blinkThreshold = output.blinkThreshold
        baselineEAR = output.baselineEAR
        blinkFeedback = output.blinkFeedback
        if !keepSimulatedFriction {
            friction = output.friction
            frictionZone = output.frictionZone
            frictionReason = output.frictionReason
        }
        blinkSafeLocked = output.blinkSafeLocked

        for event in output.emittedEvents {
            handleEmittedEvent(event)
        }
    }

    private func pan(for bounds: CGRect?) -> Float {
        guard let bounds else { return 0 }
        let width = max(1, NSScreen.main?.frame.width ?? screenSize.width)
        let normX = (bounds.midX / width) * 2.0 - 1.0 // -1 left .. +1 right
        return Float(max(-0.45, min(0.45, normX * 0.65)))
    }

    private func handleEmittedEvent(_ event: VisorEvent) {
        recentEvents.insert(event, at: 0)
        if recentEvents.count > 12 {
            recentEvents.removeLast(recentEvents.count - 12)
        }
        eventServer.broadcast(event)
        let spatialPan = pan(for: event.bounds?.cgRect ?? lockedTarget?.cgRect)

        switch event.type {
        case .lock:
            SoundFX.playLock(enabled: soundEnabled, pan: spatialPan)

        case .friction:
            if let zone = event.zone, zone != .green {
                SoundFX.playFriction(enabled: soundEnabled, zone: zone)
            }

        case .commit:
            SoundFX.playCommit(enabled: soundEnabled, pan: spatialPan)
            if let id = event.targetId, let idx = cards.firstIndex(where: { $0.id == id && $0.status == .pending }) {
                cards[idx].status = .committed
                cards[idx].progress = 1.0
                cards[idx].statusNote = "Executed via \(event.method ?? "blink")"
                activePulse = HUDPulse(
                    id: UUID(),
                    kind: .commit,
                    bounds: event.bounds?.cgRect ?? .zero,
                    label: "EXECUTED",
                    timestamp: Date().timeIntervalSince1970
                )
                cardScreenTargets.removeValue(forKey: id)
            } else {
                // Optional real macOS click on non-Flight-Deck Accessibility elements when explicitly enabled.
                var actionLabel = "COMMIT"
                if axPressOnCommitEnabled, let id = event.targetId, id.hasPrefix("ax-") {
                    if axSnapper.performPress(targetId: id) {
                        actionLabel = "CLICKED"
                    }
                }
                if let bounds = event.bounds?.cgRect {
                    activePulse = HUDPulse(
                        id: UUID(),
                        kind: .commit,
                        bounds: bounds,
                        label: actionLabel,
                        timestamp: Date().timeIntervalSince1970
                    )
                }
            }

        case .abort:
            SoundFX.playAbort(enabled: soundEnabled, pan: spatialPan)
            if let id = event.targetId, let idx = cards.firstIndex(where: { $0.id == id && $0.status == .pending }) {
                cards[idx].status = .aborted
                cards[idx].statusNote = "Aborted (\(event.reason ?? "override"))"
                activePulse = HUDPulse(
                    id: UUID(),
                    kind: .abort,
                    bounds: event.bounds?.cgRect ?? .zero,
                    label: "ABORTED",
                    timestamp: Date().timeIntervalSince1970
                )
                cardScreenTargets.removeValue(forKey: id)
            } else if let bounds = event.bounds?.cgRect ?? lockedTarget?.cgRect {
                activePulse = HUDPulse(
                    id: UUID(),
                    kind: .abort,
                    bounds: bounds,
                    label: "HOLD / ABORT",
                    timestamp: Date().timeIntervalSince1970
                )
            }

        default:
            break
        }
    }
}
