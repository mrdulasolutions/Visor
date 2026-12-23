import AppKit
import SwiftUI
import VisorKit

/// Full-screen transparent click-through helmet reticle overlay.
/// Minimal Leica-style precision brackets that glide smoothly between locked targets.
final class OverlayHUDWindow: NSWindow {
    init(controller: VisorController) {
        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        super.init(
            contentRect: screenFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.ignoresMouseEvents = true
        self.level = .screenSaver
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let rootView = OverlayHUDView(controller: controller)
        self.contentView = NSHostingView(rootView: rootView)
    }

    func syncFrame(to screen: NSScreen? = nil) {
        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screenFrame = targetScreen?.frame else { return }
        if self.frame != screenFrame {
            self.setFrame(screenFrame, display: true)
        }
    }

    func syncFrameToMainScreen() {
        syncFrame(to: nil)
    }
}

struct OverlayHUDView: View {
    @ObservedObject var controller: VisorController

    private var zoneColor: Color {
        switch controller.frictionZone {
        case .green: return Color(red: 0.18, green: 0.83, blue: 0.64)
        case .amber: return Color(red: 0.96, green: 0.65, blue: 0.14)
        case .red:   return Color(red: 0.95, green: 0.36, blue: 0.43)
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear

            // Optional raw aim dot (off by default — clean brackets feel far calmer).
            if controller.showRawGazeDot {
                ZStack {
                    Circle()
                        .strokeBorder(zoneColor.opacity(0.65), lineWidth: 1.25)
                        .background(Circle().fill(zoneColor.opacity(0.12)))
                        .frame(width: 16, height: 16)
                    Circle()
                        .fill(zoneColor)
                        .frame(width: 3.5, height: 3.5)
                }
                .position(controller.gazePoint)
            }

            // Sleek spring-gliding helmet corner brackets locked to the active target.
            if let target = controller.lockedTarget {
                PrecisionBracketView(
                    rect: target.cgRect,
                    color: zoneColor,
                    label: badgeText(for: target),
                    blinkCharge: controller.blinkCharge,
                    safeLocked: controller.blinkSafeLocked
                )
                .animation(.spring(response: 0.24, dampingFraction: 0.88), value: target.cgRect)
            }

            // Commit / Abort pulse feedback.
            if let pulse = controller.activePulse {
                PulseRingView(pulse: pulse)
            }

            // Subtle floating friction pill only when elevated.
            if controller.frictionZone != .green {
                HStack(spacing: 7) {
                    Circle()
                        .fill(zoneColor)
                        .frame(width: 6, height: 6)
                    Text(controller.frictionZone == .red
                         ? "Paused — High friction detected"
                         : "Slowing — Uncertainty detected")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(Color(red: 0.06, green: 0.07, blue: 0.09).opacity(0.86))
                        .overlay(Capsule().strokeBorder(zoneColor.opacity(0.5), lineWidth: 0.8))
                )
                .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
                .frame(maxWidth: .infinity, alignment: .top)
                .padding(.top, 14)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func badgeText(for target: SemanticTarget) -> String {
        if controller.blinkSafeLocked {
            return controller.frictionZone == .red ? "Paused" : "Safe-lock"
        }
        if controller.blinkCharge > 0.08 {
            return "Confirming…"
        }
        return target.title
    }
}

private struct PrecisionBracketView: View {
    let rect: CGRect
    let color: Color
    let label: String
    let blinkCharge: Double
    let safeLocked: Bool

    var body: some View {
        let pad: CGFloat = 5 - CGFloat(blinkCharge) * 4
        let x = rect.minX - pad
        let y = rect.minY - pad
        let w = rect.width + pad * 2
        let h = rect.height + pad * 2
        let len: CGFloat = min(20, min(w, h) * 0.24)
        let stroke: CGFloat = 1.75 + CGFloat(blinkCharge) * 1.1

        ZStack(alignment: .topLeading) {
            Path { path in
                // Top-left
                path.move(to: CGPoint(x: x, y: y + len))
                path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x + len, y: y))
                // Top-right
                path.move(to: CGPoint(x: x + w - len, y: y))
                path.addLine(to: CGPoint(x: x + w, y: y))
                path.addLine(to: CGPoint(x: x + w, y: y + len))
                // Bottom-right
                path.move(to: CGPoint(x: x + w, y: y + h - len))
                path.addLine(to: CGPoint(x: x + w, y: y + h))
                path.addLine(to: CGPoint(x: x + w - len, y: y + h))
                // Bottom-left
                path.move(to: CGPoint(x: x + len, y: y + h))
                path.addLine(to: CGPoint(x: x, y: y + h))
                path.addLine(to: CGPoint(x: x, y: y + h - len))
            }
            .stroke(color, style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
            .shadow(color: color.opacity(0.45), radius: 5)

            // Refined frosted glass badge
            HStack(spacing: 5) {
                Circle()
                    .fill(color)
                    .frame(width: 5, height: 5)
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(Color(red: 0.06, green: 0.08, blue: 0.11).opacity(0.88))
                    .overlay(Capsule().strokeBorder(color.opacity(0.45), lineWidth: 0.8))
            )
            .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
            .position(x: x + 76, y: max(18, y - 14))

            // Smooth blink-charge ring on top-right corner
            if blinkCharge > 0.05 && !safeLocked {
                ZStack {
                    Circle()
                        .stroke(color.opacity(0.22), lineWidth: 2)
                        .frame(width: 24, height: 24)
                    Circle()
                        .trim(from: 0, to: CGFloat(blinkCharge))
                        .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 24, height: 24)
                }
                .position(x: x + w - 20, y: y + 20)
            }
        }
    }
}

private struct PulseRingView: View {
    let pulse: HUDPulse
    @State private var expanded = false

    private var color: Color {
        pulse.kind == .commit
            ? Color(red: 0.18, green: 0.86, blue: 0.65)
            : Color(red: 0.95, green: 0.36, blue: 0.43)
    }

    var body: some View {
        let r = pulse.bounds
        guard r.width > 0, r.height > 0 else { return AnyView(EmptyView()) }
        let delta: CGFloat = pulse.kind == .commit ? (expanded ? -2 : 10) : (expanded ? 22 : 0)

        return AnyView(
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(color.opacity(expanded ? 0 : 0.9), lineWidth: 2.2)
                    .frame(width: max(12, r.width + delta * 2), height: max(12, r.height + delta * 2))
                    .position(x: r.midX, y: r.midY)

                HStack(spacing: 6) {
                    Image(systemName: pulse.kind == .commit ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text(pulse.label)
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(color.opacity(expanded ? 0 : 0.92)))
                .position(x: r.midX, y: r.midY)
            }
            .onAppear {
                withAnimation(.easeOut(duration: 0.46)) {
                    expanded = true
                }
            }
        )
    }
}
