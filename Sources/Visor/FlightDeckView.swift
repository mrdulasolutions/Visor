import SwiftUI
import AppKit
import VisorKit

/// Native macOS translucent glass backdrop (visionOS / macOS Liquid Glass aesthetic).
private struct GlassBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// Calm, spatial macOS Flight Deck inspired by Apple visionOS, Linear, and Dieter Rams restraint.
/// Opens to a distraction-free 2×2 glass stage; deep controls live inside the collapsible Inspector.
struct FlightDeckView: View {
    @ObservedObject var controller: VisorController
    @State private var showInspector = false

    private let emerald = Color(red: 0.20, green: 0.85, blue: 0.65)
    private let sky = Color(red: 0.28, green: 0.76, blue: 0.99)
    private let amber = Color(red: 0.96, green: 0.67, blue: 0.16)
    private let coral = Color(red: 0.95, green: 0.39, blue: 0.46)

    private var zoneColor: Color {
        switch controller.frictionZone {
        case .green: return emerald
        case .amber: return amber
        case .red:   return coral
        }
    }

    var body: some View {
        ZStack {
            // Real translucent macOS glass + calm dark tint wash
            GlassBackdrop(material: .hudWindow, blendingMode: .behindWindow)
                .ignoresSafeArea()

            Color(red: 0.035, green: 0.042, blue: 0.056)
                .opacity(0.68)
                .ignoresSafeArea()

            // Whisper-subtle ambient state aura anchored top-center
            RadialGradient(
                colors: [zoneColor.opacity(controller.lockedTarget != nil ? 0.13 : 0.06), .clear],
                center: .top,
                startRadius: 10,
                endRadius: 480
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.55), value: controller.frictionZone)
            .animation(.easeInOut(duration: 0.45), value: controller.lockedTarget?.id)

            VStack(spacing: 14) {
                topToolbar

                if shouldShowBanner {
                    contextualBanner
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 14) {
                        // Spacious 2×2 Glass Stage
                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)],
                            spacing: 14
                        ) {
                            ForEach(controller.cards) { card in
                                let isCalTarget = controller.calibrationTargetCardId == card.id
                                SpatialGlassCard(
                                    card: card,
                                    isLocked: controller.lockedTarget?.id == card.id,
                                    dwellProgress: controller.dwellCandidateId == card.id ? controller.dwellProgress : 0,
                                    blinkCharge: controller.lockedTarget?.id == card.id ? controller.blinkCharge : 0,
                                    frictionZone: controller.frictionZone,
                                    safeLocked: controller.blinkSafeLocked && controller.lockedTarget?.id == card.id,
                                    isCalibrationTarget: isCalTarget,
                                    calibrationStepLabel: isCalTarget ? "\((controller.calibrationStepIndex ?? 0) + 1) of 4" : nil,
                                    autoRunCards: controller.autoRunCards
                                )
                                .onTapGesture {
                                    if isCalTarget {
                                        controller.captureCalibrationStep(forCardId: card.id)
                                    }
                                }
                                .background(
                                    GeometryReader { geo in
                                        Color.clear
                                            .onAppear {
                                                controller.updateCardFrame(id: card.id, localRect: geo.frame(in: .named("visorDeck")), card: card)
                                            }
                                            .onChange(of: geo.frame(in: .named("visorDeck"))) { _, newFrame in
                                                if card.status == .pending {
                                                    controller.updateCardFrame(id: card.id, localRect: newFrame, card: card)
                                                }
                                            }
                                            .onChange(of: card.status) { _, status in
                                                if status == .pending {
                                                    controller.updateCardFrame(id: card.id, localRect: geo.frame(in: .named("visorDeck")), card: card)
                                                }
                                            }
                                    }
                                )
                            }
                        }

                        // Single sleek floating status capsule (replaces cluttered footer)
                        floatingControlCapsule
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if showInspector {
                        inspectorPanel
                            .frame(width: 268)
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .padding(.bottom, 18)
        }
        .frame(minWidth: 860, minHeight: 580)
        .coordinateSpace(name: "visorDeck")
        .foregroundStyle(.white)
        .animation(.spring(response: 0.30, dampingFraction: 0.88), value: showInspector)
        .animation(.easeInOut(duration: 0.22), value: shouldShowBanner)
        .onAppear {
            controller.setDeckVisible(true)
            controller.reprojectAllCardTargets()
        }
        .onDisappear {
            controller.setDeckVisible(false)
        }
    }

    // MARK: - Top Toolbar

    private var topToolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                VisorEmblem(color: controller.faceDetected ? zoneColor : .white.opacity(0.6))
                VStack(alignment: .leading, spacing: 0.5) {
                    Text("Visor")
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(-0.2)
                    Text(toolbarSubtitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }

            Spacer()

            // Clean segmented mode switcher
            HStack(spacing: 2) {
                ModeSegment(title: "Head", active: !controller.pointerFallbackEnabled && !controller.useEyeFusion) {
                    controller.pointerFallbackEnabled = false
                    controller.useEyeFusion = false
                }
                ModeSegment(title: "Head + Eye", active: !controller.pointerFallbackEnabled && controller.useEyeFusion) {
                    controller.pointerFallbackEnabled = false
                    controller.useEyeFusion = true
                }
                ModeSegment(title: "Pointer", active: controller.pointerFallbackEnabled) {
                    controller.pointerFallbackEnabled = true
                }
            }
            .padding(3)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.055))
                    .overlay(specularCapsuleBorder)
            )

            Spacer()

            HStack(spacing: 7) {
                let needsCal = controller.calibratedSamples < 4
                Button(action: { controller.startQuickCalibrate() }) {
                    HStack(spacing: 5) {
                        Image(systemName: "viewfinder")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Calibrate")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(needsCal ? emerald.opacity(0.20) : Color.white.opacity(0.065))
                            .overlay(
                                Capsule().strokeBorder(needsCal ? emerald.opacity(0.55) : Color.white.opacity(0.10), lineWidth: 0.8)
                            )
                    )
                    .foregroundStyle(needsCal ? emerald : .white.opacity(0.88))
                }
                .buttonStyle(.plain)

                ToolbarIconButton(systemName: "arrow.counterclockwise", help: "Reset Deck") {
                    controller.resetDeck()
                }
                ToolbarIconButton(
                    systemName: controller.soundEnabled ? "speaker.wave.2" : "speaker.slash",
                    active: controller.soundEnabled,
                    help: controller.soundEnabled ? "Mute Acoustic Feedback" : "Enable Acoustic Feedback"
                ) {
                    controller.soundEnabled.toggle()
                }
                ToolbarIconButton(
                    systemName: "slider.horizontal.3",
                    active: showInspector,
                    help: showInspector ? "Hide Inspector" : "Show Inspector"
                ) {
                    showInspector.toggle()
                }
            }
        }
        .padding(.leading, 64)
    }

    private var toolbarSubtitle: String {
        if controller.calibrationStepIndex != nil { return "Calibrating…" }
        if !controller.cameraEnabled { return "Camera paused" }
        if controller.faceDetected {
            return controller.frictionZone == .green ? "Ready" : (controller.frictionZone == .amber ? "Holding — Unsure" : "Paused")
        }
        return controller.cameraStatusText
    }

    // MARK: - Contextual Banner

    private var shouldShowBanner: Bool {
        controller.calibrationStepIndex != nil || controller.calibrationMessage != nil || controller.calibratedSamples < 4
    }

    private var contextualBanner: some View {
        let isCal = controller.calibrationStepIndex != nil
        let accent = isCal ? sky : (controller.calibratedSamples >= 4 ? emerald : Color.white.opacity(0.8))

        return HStack(spacing: 10) {
            Image(systemName: isCal ? "target" : (controller.calibratedSamples >= 4 ? "checkmark.circle.fill" : "sparkles"))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(accent)

            Text(controller.calibrationMessage ?? "Run a 5-second 4-dot setup so Visor locks smoothly onto each card.")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))

            Spacer()

            if isCal {
                Button("Capture") { controller.captureCalibrationStep() }
                    .buttonStyle(PillButtonStyle(tint: accent, filled: true))
                Button("Cancel") { controller.cancelQuickCalibrate() }
                    .buttonStyle(PillButtonStyle(tint: .white.opacity(0.7), filled: false))
            } else if controller.calibratedSamples >= 4 {
                Button("Done") {
                    withAnimation { controller.calibrationMessage = nil }
                }
                .buttonStyle(PillButtonStyle(tint: .white.opacity(0.72), filled: false))
            } else {
                Button("Begin Setup") { controller.startQuickCalibrate() }
                    .buttonStyle(PillButtonStyle(tint: emerald, filled: true))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isCal ? sky.opacity(0.11) : Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(isCal ? sky.opacity(0.45) : Color.white.opacity(0.09), lineWidth: 0.8)
                )
        )
    }

    // MARK: - Floating Control Capsule

    private var floatingControlCapsule: some View {
        HStack(spacing: 16) {
            // Subtle integrated live eye-openness micro-bar
            HStack(spacing: 7) {
                Image(systemName: controller.isEyeClosed ? "eye.slash" : "eye")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(controller.isEyeClosed ? amber : emerald)
                    .frame(width: 14)

                GeometryReader { geo in
                    let normEAR = max(0, min(1, controller.averageEAR / 0.38))
                    let normThresh = max(0, min(1, controller.blinkThreshold / 0.38))
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        Capsule()
                            .fill(controller.isEyeClosed ? amber : emerald.opacity(0.9))
                            .frame(width: max(3, geo.size.width * CGFloat(normEAR)))
                            .animation(.easeOut(duration: 0.05), value: normEAR)
                        Rectangle()
                            .fill(Color.white.opacity(0.85))
                            .frame(width: 1.5, height: 8)
                            .offset(x: geo.size.width * CGFloat(normThresh) - 0.75)
                    }
                }
                .frame(width: 58, height: 5)
            }

            Divider().frame(height: 14).overlay(Color.white.opacity(0.12))

            CapsuleHint(label: "Turn", action: "Lock")
            CapsuleHint(label: "Slow blink", action: "Approve")
            CapsuleHint(label: "Shake", action: "Abort")

            Spacer()

            if let fb = controller.blinkFeedback, Date().timeIntervalSince1970 - fb.timestamp < 2.4 {
                Text(fb.label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(fb.kind == .longCommit || fb.kind == .doubleCommit ? emerald : .white.opacity(0.55))
                    .lineLimit(1)
                    .transition(.opacity)
            } else {
                Text("Space · Esc")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.32))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.05))
                .overlay(specularCapsuleBorder)
        )
    }

    // MARK: - Collapsible Inspector Panel

    private var inspectorPanel: some View {
        VStack(spacing: 12) {
            InspectorCard(
                title: "Optics",
                badge: controller.currentFPS > 0 && controller.cameraRunning ? "\(Int(controller.currentFPS.rounded())) fps" : "Idle",
                badgeColor: controller.faceDetected ? emerald : .white.opacity(0.42)
            ) {
                HStack(spacing: 8) {
                    QuadrantCompassView(normalizedPoint: controller.normalizedGazePoint, color: zoneColor)
                        .frame(height: 76)
                    WireframePreviewCanvas(
                        points: controller.previewPoints,
                        color: zoneColor,
                        isEyeClosed: controller.isEyeClosed
                    )
                    .frame(height: 76)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.black.opacity(0.34))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.07), lineWidth: 0.7))
                    )
                }

                HStack(spacing: 6) {
                    SmallGlassAction(title: "Recenter", icon: "scope", active: false) {
                        controller.recenterGaze()
                    }
                    SmallGlassAction(title: controller.showRawGazeDot ? "Dot On" : "Dot Off", icon: "smallcircle.filled.circle", active: controller.showRawGazeDot, tint: emerald) {
                        controller.showRawGazeDot.toggle()
                    }
                }
            }

            InspectorCard(
                title: "Blink & Confidence",
                badge: controller.frictionZone.label.capitalized,
                badgeColor: zoneColor
            ) {
                HStack(spacing: 3) {
                    ForEach(BlinkSensitivity.allCases, id: \.self) { level in
                        let selected = controller.blinkSensitivity == level
                        Button(action: { controller.blinkSensitivity = level }) {
                            Text(level == .balanced ? "Balanced" : level.rawValue.capitalized)
                                .font(.system(size: 10, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4.5)
                                .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.white.opacity(0.14) : Color.clear))
                                .foregroundStyle(selected ? .white : .white.opacity(0.48))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Friction")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.55))
                        Spacer()
                        Text("\(Int((controller.friction * 100).rounded()))%")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(zoneColor)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08))
                            Capsule()
                                .fill(zoneColor)
                                .frame(width: max(4, geo.size.width * CGFloat(controller.friction)))
                                .animation(.easeOut(duration: 0.14), value: controller.friction)
                        }
                    }
                    .frame(height: 5)

                    HStack(spacing: 5) {
                        SimChip(title: "Calm", color: emerald) { controller.simulateFrictionBurst(zone: .green) }
                        SimChip(title: "Unsure", color: amber) { controller.simulateFrictionBurst(zone: .amber) }
                        SimChip(title: "Stop", color: coral) { controller.simulateFrictionBurst(zone: .red) }
                    }
                }

                Divider().overlay(Color.white.opacity(0.07))

                // Audition acoustic earcons directly
                HStack(spacing: 5) {
                    Text("Earcons")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                    Spacer()
                    EarconTestButton("Lock") { SoundFX.playLock(enabled: true, pan: -0.25) }
                    EarconTestButton("Go") { SoundFX.playCommit(enabled: true, pan: 0) }
                    EarconTestButton("Abort") { SoundFX.playAbort(enabled: true, pan: 0.25) }
                }
            }

            InspectorCard(
                title: "Activity",
                badge: controller.autoRunCards ? "Auto" : "Manual",
                badgeColor: controller.autoRunCards ? sky : .white.opacity(0.42)
            ) {
                VStack(alignment: .leading, spacing: 6) {
                    if controller.recentEvents.isEmpty {
                        Text("Waiting for intent…")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.35))
                            .padding(.vertical, 4)
                    } else {
                        ForEach(controller.recentEvents.prefix(4)) { event in
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(eventColor(event.type))
                                    .frame(width: 5, height: 5)
                                Text(event.summaryLine)
                                    .font(.system(size: 10.2, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.75))
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Spacer(minLength: 2)

                HStack {
                    Button(action: { controller.autoRunCards.toggle() }) {
                        Label(controller.autoRunCards ? "Pause Bars" : "Auto-Run", systemImage: controller.autoRunCards ? "pause.fill" : "play.fill")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.07)))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Text(":47777")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.32))
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var specularCapsuleBorder: some View {
        Capsule()
            .strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.20), Color.white.opacity(0.05)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.75
            )
    }

    private func eventColor(_ type: VisorEventType) -> Color {
        switch type {
        case .lock:     return sky
        case .unlock:   return .white.opacity(0.35)
        case .commit:   return emerald
        case .friction: return amber
        case .abort:    return coral
        }
    }
}

// MARK: - Spatial Glass Card (Dieter Rams restraint at rest, visionOS focus glow on lock)

private struct SpatialGlassCard: View {
    let card: AgentProposalCard
    let isLocked: Bool
    let dwellProgress: Double
    let blinkCharge: Double
    let frictionZone: FrictionZone
    let safeLocked: Bool
    let isCalibrationTarget: Bool
    let calibrationStepLabel: String?
    let autoRunCards: Bool

    private let emerald = Color(red: 0.20, green: 0.85, blue: 0.65)
    private let sky = Color(red: 0.28, green: 0.76, blue: 0.99)
    private let amber = Color(red: 0.96, green: 0.67, blue: 0.16)
    private let coral = Color(red: 0.95, green: 0.39, blue: 0.46)

    private var isActive: Bool { isLocked || isCalibrationTarget }

    private var activeAccent: Color {
        if isCalibrationTarget { return sky }
        if card.status == .committed { return emerald }
        if card.status == .aborted { return coral }
        switch frictionZone {
        case .green: return card.destructive ? amber : emerald
        case .amber: return amber
        case .red:   return coral
        }
    }

    private var iconName: String {
        switch card.kind {
        case "diff":    return "chevron.left.forwardslash.chevron.right"
        case "command": return "cylinder.split.1x2"
        case "email":   return "paperplane"
        case "browser": return "square.stack"
        default:        return "sparkle"
        }
    }

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11)
                            .fill(isActive || card.status != .pending ? activeAccent.opacity(0.18) : Color.white.opacity(0.065))
                            .frame(width: 36, height: 36)
                        Image(systemName: iconName)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(isActive || card.status != .pending ? activeAccent : .white.opacity(0.68))
                    }

                    if card.destructive && card.status == .pending {
                        Text("High Risk")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(isActive ? amber : .white.opacity(0.5))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(isActive ? amber.opacity(0.16) : Color.white.opacity(0.06)))
                    }

                    Spacer()
                    statusBadge
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(card.title)
                        .font(.system(size: 18, weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(.white.opacity(isActive ? 1.0 : 0.90))

                    Text(card.subtitle)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(isActive ? 0.56 : 0.40))
                }

                Text(card.statusNote ?? card.detail)
                    .font(.system(size: 12.5))
                    .lineSpacing(2.2)
                    .foregroundStyle(.white.opacity(isActive ? 0.78 : 0.56))
                    .lineLimit(2)
                    .frame(minHeight: 38, alignment: .topLeading)

                Spacer(minLength: 8)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(footerLabel)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(isActive ? activeAccent : .white.opacity(0.36))
                        Spacer()
                        if card.status == .pending && autoRunCards && !isLocked {
                            Text("\(Int((card.progress * 100).rounded()))%")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.065))
                            if isLocked && blinkCharge > 0.04 {
                                Capsule()
                                    .fill(emerald)
                                    .frame(width: max(6, geo.size.width * CGFloat(blinkCharge)))
                            } else if dwellProgress > 0.05 && !isLocked && card.status == .pending {
                                Capsule()
                                    .fill(sky)
                                    .frame(width: max(6, geo.size.width * CGFloat(dwellProgress)))
                            } else if autoRunCards || card.status != .pending {
                                Capsule()
                                    .fill(activeAccent.opacity(card.status == .pending ? 0.8 : 0.45))
                                    .frame(width: max(4, geo.size.width * CGFloat(card.progress)))
                            } else if isLocked {
                                Capsule()
                                    .fill(activeAccent.opacity(0.34))
                                    .frame(width: geo.size.width)
                            }
                        }
                    }
                    .frame(height: 4.5)
                }
            }
            .padding(20)
            .opacity(isCalibrationTarget ? 0.25 : 1.0)
            .blur(radius: isCalibrationTarget ? 1.5 : 0)

            // Elegant calibration ring (clean unobstructed focus)
            if isCalibrationTarget {
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(sky.opacity(0.16))
                            .frame(width: 68, height: 68)
                        Circle()
                            .strokeBorder(sky, lineWidth: 2)
                            .frame(width: 48, height: 48)
                        Circle()
                            .fill(sky)
                            .frame(width: 10, height: 10)
                    }
                    .shadow(color: sky.opacity(0.55), radius: 16)
                    Text("Look here · Press Space")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(sky)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(
                        isCalibrationTarget
                            ? sky.opacity(0.10)
                            : Color.white.opacity(isLocked ? 0.085 : (card.status == .pending ? 0.048 : 0.025))
                    )

                // visionOS-style specular top sheen on focus
                if isActive {
                    RadialGradient(
                        colors: [activeAccent.opacity(0.16), .clear],
                        center: .top,
                        startRadius: 4,
                        endRadius: 210
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(
                    LinearGradient(
                        colors: isActive
                            ? [activeAccent.opacity(0.85), activeAccent.opacity(0.28)]
                            : [Color.white.opacity(dwellProgress > 0.05 ? 0.35 : 0.16), Color.white.opacity(0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isActive ? 1.4 : 0.8
                )
        )
        .shadow(
            color: isActive ? activeAccent.opacity(0.16) : Color.black.opacity(0.22),
            radius: isActive ? 22 : 10,
            y: isActive ? 8 : 4
        )
        .scaleEffect(isActive ? 1.008 : 1.0)
        .opacity(card.status == .pending ? 1.0 : 0.65)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: isLocked)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: isCalibrationTarget)
    }

    @ViewBuilder
    private var statusBadge: some View {
        if isCalibrationTarget, let label = calibrationStepLabel {
            BadgePill(text: label, color: sky, icon: "dot.scope")
        } else if card.status == .committed {
            BadgePill(text: "Approved", color: emerald, icon: "checkmark.circle.fill")
        } else if card.status == .aborted {
            BadgePill(text: "Aborted", color: coral, icon: "xmark.circle.fill")
        } else if safeLocked {
            BadgePill(text: "Safe-Lock", color: amber, icon: "lock.fill")
        } else if isLocked {
            BadgePill(text: "Locked", color: emerald, icon: "viewfinder")
        } else if dwellProgress > 0.05 {
            BadgePill(text: "Focusing", color: sky, icon: "circle.dotted")
        }
    }

    private var footerLabel: String {
        if isCalibrationTarget { return "Turn chin gently · Press Space" }
        switch card.status {
        case .committed: return "Sent to agent"
        case .aborted:   return "Halted before execution"
        case .pending:
            if safeLocked { return "Relax brow to unlock commit" }
            if isLocked { return "Slow blink to approve" }
            if !autoRunCards { return "Turn to lock" }
            switch frictionZone {
            case .green: return "Running normally"
            case .amber: return card.destructive ? "Held for confirmation" : "Auto-slowing"
            case .red:   return "Paused by friction"
            }
        }
    }
}

// MARK: - Supporting Components

private struct VisorEmblem: View {
    let color: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9)
                .fill(color.opacity(0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(
                            LinearGradient(colors: [color.opacity(0.55), color.opacity(0.15)], startPoint: .top, endPoint: .bottom),
                            lineWidth: 0.9
                        )
                )
                .frame(width: 30, height: 30)
            Image(systemName: "viewfinder")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(color)
        }
    }
}

private struct InspectorCard<Content: View>: View {
    let title: String
    let badge: String
    let badgeColor: Color
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
                Spacer()
                Text(badge)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(badgeColor.opacity(0.14)))
            }
            content()
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 15)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 15)
                        .strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 0.75
                        )
                )
        )
    }
}

private struct ModeSegment: View {
    let title: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Capsule().fill(active ? Color.white.opacity(0.15) : Color.clear))
                .foregroundStyle(active ? .white : .white.opacity(0.5))
        }
        .buttonStyle(.plain)
    }
}

private struct ToolbarIconButton: View {
    let systemName: String
    var active: Bool = false
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 29, height: 29)
                .background(
                    Circle()
                        .fill(active ? Color.white.opacity(0.14) : Color.white.opacity(0.055))
                        .overlay(
                            Circle().strokeBorder(
                                LinearGradient(colors: [Color.white.opacity(0.18), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                                lineWidth: 0.7
                            )
                        )
                )
                .foregroundStyle(active ? .white : .white.opacity(0.68))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct SmallGlassAction: View {
    let title: String
    let icon: String
    let active: Bool
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 10.5, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8).fill(active ? tint.opacity(0.18) : Color.white.opacity(0.06)))
                .foregroundStyle(active ? tint : .white.opacity(0.8))
        }
        .buttonStyle(.plain)
    }
}

private struct BadgePill: View {
    let text: String
    let color: Color
    let icon: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .semibold))
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8.5)
        .padding(.vertical, 3.5)
        .background(Capsule().fill(color.opacity(0.15)))
    }
}

private struct CapsuleHint: View {
    let label: String
    let action: String

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.78))
            Text(action)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.38))
        }
    }
}

private struct SimChip: View {
    let title: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 7).fill(color.opacity(0.13)))
                .foregroundStyle(color)
        }
        .buttonStyle(.plain)
    }
}

private struct EarconTestButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9.5, weight: .medium))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                .foregroundStyle(.white.opacity(0.72))
        }
        .buttonStyle(.plain)
    }
}

private struct PillButtonStyle: ButtonStyle {
    let tint: Color
    let filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Capsule().fill(filled ? tint.opacity(0.22) : Color.white.opacity(0.08)))
            .foregroundStyle(tint)
            .opacity(configuration.isPressed ? 0.72 : 1.0)
    }
}

private struct WireframePreviewCanvas: View {
    let points: [CGPoint]
    let color: Color
    let isEyeClosed: Bool

    var body: some View {
        Canvas { context, size in
            if points.isEmpty {
                let text = Text("No face")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.3))
                context.draw(text, at: CGPoint(x: size.width * 0.5, y: size.height * 0.5))
                return
            }
            let dotColor = isEyeClosed ? Color(red: 0.96, green: 0.67, blue: 0.16) : color
            for p in points {
                let dot = CGRect(x: p.x * size.width - 1.15, y: p.y * size.height - 1.15, width: 2.3, height: 2.3)
                context.fill(Path(ellipseIn: dot), with: .color(dotColor.opacity(0.84)))
            }
        }
    }
}

private struct QuadrantCompassView: View {
    let normalizedPoint: CGPoint
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let px = max(8, min(w - 8, normalizedPoint.x * w))
            let py = max(8, min(h - 8, normalizedPoint.y * h))

            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.black.opacity(0.34))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.07), lineWidth: 0.7))

                Path { p in
                    p.move(to: CGPoint(x: w * 0.5, y: 6))
                    p.addLine(to: CGPoint(x: w * 0.5, y: h - 6))
                    p.move(to: CGPoint(x: 6, y: h * 0.5))
                    p.addLine(to: CGPoint(x: w - 6, y: h * 0.5))
                }
                .stroke(Color.white.opacity(0.1), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

                Circle()
                    .fill(color.opacity(0.24))
                    .frame(width: 15, height: 15)
                    .position(x: px, y: py)

                Circle()
                    .fill(color)
                    .frame(width: 5.5, height: 5.5)
                    .position(x: px, y: py)
            }
        }
    }
}
