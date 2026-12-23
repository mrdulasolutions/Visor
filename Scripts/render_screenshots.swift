import SwiftUI
import AppKit

/// Generates crisp Retina showcase screenshots of Visor's actual visual design system
/// for README & GitHub documentation (no personal desktop clutter, no webcam photo).
@MainActor
enum ScreenshotMode {
    case heroLocked
    case inspectorAmber
    case calibration
}

private let emerald = Color(red: 0.20, green: 0.85, blue: 0.65)
private let sky = Color(red: 0.28, green: 0.76, blue: 0.99)
private let amber = Color(red: 0.96, green: 0.67, blue: 0.16)
private let coral = Color(red: 0.95, green: 0.39, blue: 0.46)

private struct MockCard: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let detail: String
    let icon: String
    let destructive: Bool
    let progress: Double
    let state: String // idle, locked, safelock, cal, approved
}

private struct VisorShowcaseView: View {
    let mode: ScreenshotMode

    var zoneColor: Color {
        switch mode {
        case .heroLocked: return emerald
        case .inspectorAmber: return amber
        case .calibration: return sky
        }
    }

    var cards: [MockCard] {
        switch mode {
        case .heroLocked:
            return [
                MockCard(id: "1", title: "Apply Refactor Diff", subtitle: "auth/session.swift · +18 / -9 lines", detail: "Collapse duplicate token refresh retry loop into single async helper.", icon: "chevron.left.forwardslash.chevron.right", destructive: false, progress: 0.62, state: "locked"),
                MockCard(id: "2", title: "Run DB Migration", subtitle: "prod-replica · drop legacy_sessions", detail: "psql -c \"ALTER TABLE sessions DROP COLUMN legacy_token;\"", icon: "cylinder.split.1x2", destructive: true, progress: 0.18, state: "idle"),
                MockCard(id: "3", title: "Send Follow-up Note", subtitle: "To: Maya Chen · Re: Prototype review", detail: "Tightened the draft to 3 lines and attached the latency trace.", icon: "paperplane", destructive: false, progress: 0.35, state: "idle"),
                MockCard(id: "4", title: "Archive 14 Idle Tabs", subtitle: "Browser · untouched > 4 hours", detail: "Moves stale docs & PR tabs into a single recoverable group.", icon: "square.stack", destructive: false, progress: 1.0, state: "approved")
            ]
        case .inspectorAmber:
            return [
                MockCard(id: "1", title: "Apply Refactor Diff", subtitle: "auth/session.swift · +18 / -9 lines", detail: "Collapse duplicate token refresh retry loop into single async helper.", icon: "chevron.left.forwardslash.chevron.right", destructive: false, progress: 1.0, state: "approved"),
                MockCard(id: "2", title: "Run DB Migration", subtitle: "prod-replica · drop legacy_sessions", detail: "psql -c \"ALTER TABLE sessions DROP COLUMN legacy_token;\"", icon: "cylinder.split.1x2", destructive: true, progress: 0.24, state: "safelock"),
                MockCard(id: "3", title: "Send Follow-up Note", subtitle: "To: Maya Chen · Re: Prototype review", detail: "Tightened the draft to 3 lines and attached the latency trace.", icon: "paperplane", destructive: false, progress: 0.18, state: "idle"),
                MockCard(id: "4", title: "Archive 14 Idle Tabs", subtitle: "Browser · untouched > 4 hours", detail: "Moves stale docs & PR tabs into a single recoverable group.", icon: "square.stack", destructive: false, progress: 0.12, state: "idle")
            ]
        case .calibration:
            return [
                MockCard(id: "1", title: "Apply Refactor Diff", subtitle: "auth/session.swift · +18 / -9 lines", detail: "Collapse duplicate token refresh retry loop into single async helper.", icon: "chevron.left.forwardslash.chevron.right", destructive: false, progress: 0.0, state: "cal"),
                MockCard(id: "2", title: "Run DB Migration", subtitle: "prod-replica · drop legacy_sessions", detail: "psql -c \"ALTER TABLE sessions DROP COLUMN legacy_token;\"", icon: "cylinder.split.1x2", destructive: true, progress: 0.0, state: "idle"),
                MockCard(id: "3", title: "Send Follow-up Note", subtitle: "To: Maya Chen · Re: Prototype review", detail: "Tightened the draft to 3 lines and attached the latency trace.", icon: "paperplane", destructive: false, progress: 0.0, state: "idle"),
                MockCard(id: "4", title: "Archive 14 Idle Tabs", subtitle: "Browser · untouched > 4 hours", detail: "Moves stale docs & PR tabs into a single recoverable group.", icon: "square.stack", destructive: false, progress: 0.0, state: "idle")
            ]
        }
    }

    var body: some View {
        let winW: CGFloat = mode == .inspectorAmber ? 1040 : 880
        let winH: CGFloat = 600
        let canvasW: CGFloat = winW + 96
        let canvasH: CGFloat = winH + 92

        ZStack {
            // Moody macOS studio backdrop
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.08, blue: 0.13),
                    Color(red: 0.03, green: 0.05, blue: 0.09),
                    Color(red: 0.05, green: 0.10, blue: 0.12)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(colors: [zoneColor.opacity(0.16), .clear], center: UnitPoint(x: 0.35, y: 0.25), startRadius: 30, endRadius: 460)
            RadialGradient(colors: [sky.opacity(0.12), .clear], center: UnitPoint(x: 0.80, y: 0.80), startRadius: 20, endRadius: 420)

            // Frosted macOS Window Frame
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.065, green: 0.080, blue: 0.108).opacity(0.92), Color(red: 0.045, green: 0.056, blue: 0.078).opacity(0.95)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RadialGradient(colors: [zoneColor.opacity(0.12), .clear], center: .top, startRadius: 10, endRadius: 420)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(
                                LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                                lineWidth: 1
                            )
                    )
                    .shadow(color: .black.opacity(0.55), radius: 36, y: 18)

                VStack(spacing: 14) {
                    toolbar

                    if mode == .calibration {
                        banner
                    }

                    HStack(alignment: .top, spacing: 14) {
                        VStack(spacing: 14) {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                                ForEach(cards) { card in
                                    cardView(card)
                                }
                            }
                            capsuleBar
                        }
                        if mode == .inspectorAmber {
                            inspector
                                .frame(width: 256)
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 14)
                .padding(.bottom, 18)

                // macOS traffic lights
                HStack(spacing: 8) {
                    Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 11.5, height: 11.5)
                    Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 11.5, height: 11.5)
                    Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25)).frame(width: 11.5, height: 11.5)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.leading, 18)
                .padding(.top, 20)
            }
            .frame(width: winW, height: winH)
        }
        .frame(width: canvasW, height: canvasH)
        .foregroundStyle(.white)
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(zoneColor.opacity(0.16))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(zoneColor.opacity(0.5), lineWidth: 0.9))
                        .frame(width: 30, height: 30)
                    Image(systemName: "viewfinder")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(zoneColor)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Visor").font(.system(size: 15, weight: .semibold))
                    Text(mode == .calibration ? "Calibrating…" : (mode == .inspectorAmber ? "Holding — Unsure" : "Ready"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }

            Spacer()

            HStack(spacing: 2) {
                Text("Head").font(.system(size: 11.5, weight: .semibold)).padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(Color.white.opacity(0.15)))
                Text("Head + Eye").font(.system(size: 11.5, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 5).foregroundStyle(.white.opacity(0.5))
                Text("Pointer").font(.system(size: 11.5, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 5).foregroundStyle(.white.opacity(0.5))
            }
            .padding(3)
            .background(Capsule().fill(Color.white.opacity(0.055)).overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.7)))

            Spacer()

            HStack(spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: "viewfinder").font(.system(size: 11, weight: .semibold))
                    Text("Calibrate").font(.system(size: 11.5, weight: .medium))
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(mode == .calibration ? sky.opacity(0.22) : Color.white.opacity(0.065)).overlay(Capsule().strokeBorder(mode == .calibration ? sky.opacity(0.55) : Color.white.opacity(0.1), lineWidth: 0.8)))
                .foregroundStyle(mode == .calibration ? sky : .white.opacity(0.88))

                iconBtn("arrow.counterclockwise", active: false)
                iconBtn("speaker.wave.2", active: true)
                iconBtn("slider.horizontal.3", active: mode == .inspectorAmber)
            }
        }
        .padding(.leading, 64)
    }

    private func iconBtn(_ name: String, active: Bool) -> some View {
        Image(systemName: name)
            .font(.system(size: 12, weight: .medium))
            .frame(width: 29, height: 29)
            .background(Circle().fill(active ? Color.white.opacity(0.14) : Color.white.opacity(0.055)).overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.7)))
            .foregroundStyle(active ? .white : .white.opacity(0.68))
    }

    private var banner: some View {
        HStack(spacing: 10) {
            Image(systemName: "target").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(sky)
            Text("Step 1 of 4 · Turn your chin toward the glowing ring, then press Space.")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.9))
            Spacer()
            Text("Capture").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 11).padding(.vertical, 5).background(Capsule().fill(sky.opacity(0.24))).foregroundStyle(sky)
            Text("Cancel").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 11).padding(.vertical, 5).background(Capsule().fill(Color.white.opacity(0.08))).foregroundStyle(.white.opacity(0.75))
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12).fill(sky.opacity(0.12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(sky.opacity(0.45), lineWidth: 0.8)))
    }

    private func cardView(_ c: MockCard) -> some View {
        let isLocked = c.state == "locked" || c.state == "safelock"
        let isCal = c.state == "cal"
        let isApproved = c.state == "approved"
        let isActive = isLocked || isCal
        let accent = isCal ? sky : (c.state == "safelock" ? amber : (isApproved || isLocked ? emerald : .white))

        return ZStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11)
                            .fill(isActive || isApproved ? accent.opacity(0.18) : Color.white.opacity(0.065))
                            .frame(width: 36, height: 36)
                        Image(systemName: c.icon)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(isActive || isApproved ? accent : .white.opacity(0.68))
                    }
                    if c.destructive {
                        Text("High Risk").font(.system(size: 10, weight: .medium))
                            .foregroundStyle(isActive ? amber : .white.opacity(0.5))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(isActive ? amber.opacity(0.16) : Color.white.opacity(0.06)))
                    }
                    Spacer()
                    if isCal { badge("1 of 4", sky, "dot.scope") }
                    else if c.state == "locked" { badge("Locked", emerald, "viewfinder") }
                    else if c.state == "safelock" { badge("Safe-Lock", amber, "lock.fill") }
                    else if isApproved { badge("Approved", emerald, "checkmark.circle.fill") }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(c.title).font(.system(size: 17.5, weight: .semibold)).tracking(-0.3).foregroundStyle(.white.opacity(isActive ? 1 : 0.9))
                    Text(c.subtitle).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(isActive ? 0.56 : 0.40))
                }

                Text(c.detail).font(.system(size: 12.2)).lineSpacing(2).foregroundStyle(.white.opacity(isActive ? 0.78 : 0.56)).lineLimit(2)

                Spacer(minLength: 6)

                VStack(alignment: .leading, spacing: 6) {
                    Text(isCal ? "Turn chin gently · Press Space" : (c.state == "safelock" ? "Relax brow to unlock commit" : (c.state == "locked" ? "Slow blink to approve" : (isApproved ? "Sent to agent" : "Turn to lock"))))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isActive ? accent : .white.opacity(0.36))
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.065))
                            Capsule().fill(isActive || isApproved ? accent.opacity(0.85) : Color.white.opacity(0.14))
                                .frame(width: max(0, geo.size.width * c.progress))
                        }
                    }
                    .frame(height: 4.5)
                }
            }
            .padding(19)
            .opacity(isCal ? 0.22 : 1.0)
            .blur(radius: isCal ? 1.5 : 0)

            if isCal {
                VStack(spacing: 10) {
                    ZStack {
                        Circle().fill(sky.opacity(0.18)).frame(width: 70, height: 70)
                        Circle().strokeBorder(sky, lineWidth: 2).frame(width: 48, height: 48)
                        Circle().fill(sky).frame(width: 10, height: 10)
                    }
                    Text("Look here · Press Space")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(sky)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: mode == .calibration ? 198 : 220, alignment: .topLeading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(isCal ? sky.opacity(0.10) : Color.white.opacity(isLocked ? 0.085 : (isApproved ? 0.03 : 0.048)))
                if isActive {
                    RadialGradient(colors: [accent.opacity(0.18), .clear], center: .top, startRadius: 4, endRadius: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(
                    LinearGradient(
                        colors: isActive ? [accent.opacity(0.9), accent.opacity(0.28)] : [Color.white.opacity(0.16), Color.white.opacity(0.04)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: isActive ? 1.5 : 0.8
                )
        )
        .opacity(isApproved ? 0.72 : 1.0)
    }

    private func badge(_ text: String, _ color: Color, _ icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9.5, weight: .semibold))
            Text(text).font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8.5).padding(.vertical, 3.5)
        .background(Capsule().fill(color.opacity(0.16)))
    }

    private var capsuleBar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 7) {
                Image(systemName: "eye").font(.system(size: 11, weight: .medium)).foregroundStyle(zoneColor)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10)).frame(width: 58, height: 5)
                    Capsule().fill(zoneColor).frame(width: 44, height: 5)
                    Rectangle().fill(Color.white.opacity(0.88)).frame(width: 1.5, height: 8).offset(x: 31)
                }
            }
            Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 14)
            hint("Turn", "Lock")
            hint("Slow blink", "Approve")
            hint("Shake", "Abort")
            Spacer()
            Text(mode == .inspectorAmber ? "Safe-lock engaged" : "Space · Esc")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(mode == .inspectorAmber ? amber : .white.opacity(0.32))
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(Capsule().fill(Color.white.opacity(0.05)).overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)))
    }

    private func hint(_ a: String, _ b: String) -> some View {
        HStack(spacing: 4) {
            Text(a).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.78))
            Text(b).font(.system(size: 11)).foregroundStyle(.white.opacity(0.38))
        }
    }

    private var inspector: some View {
        VStack(spacing: 12) {
            inspectorBox("Optics", badge: "30 fps", badgeColor: emerald) {
                HStack(spacing: 8) {
                    // Mini 2x2 compass
                    GeometryReader { geo in
                        let w = geo.size.width
                        let h = geo.size.height
                        ZStack {
                            RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.35)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7))
                            Path { p in
                                p.move(to: CGPoint(x: w * 0.5, y: 6)); p.addLine(to: CGPoint(x: w * 0.5, y: h - 6))
                                p.move(to: CGPoint(x: 6, y: h * 0.5)); p.addLine(to: CGPoint(x: w - 6, y: h * 0.5))
                            }.stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                            Circle().fill(amber.opacity(0.24)).frame(width: 15, height: 15).position(x: w * 0.72, y: h * 0.30)
                            Circle().fill(amber).frame(width: 5.5, height: 5.5).position(x: w * 0.72, y: h * 0.30)
                        }
                    }
                    .frame(height: 76)

                    // Clean synthetic wireframe icon
                    ZStack {
                        RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.35)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7))
                        Image(systemName: "faceid").font(.system(size: 30, weight: .light)).foregroundStyle(amber.opacity(0.72))
                    }
                    .frame(height: 76)
                }
            }

            inspectorBox("Blink & Confidence", badge: "Unsure", badgeColor: amber) {
                HStack(spacing: 3) {
                    Text("Easy").font(.system(size: 10)).frame(maxWidth: .infinity).padding(.vertical, 4).foregroundStyle(.white.opacity(0.5))
                    Text("Balanced").font(.system(size: 10, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.14)))
                    Text("Strict").font(.system(size: 10)).frame(maxWidth: .infinity).padding(.vertical, 4).foregroundStyle(.white.opacity(0.5))
                }
                .padding(2).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Friction").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55))
                        Spacer()
                        Text("58%").font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(amber)
                    }
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08)).frame(height: 5)
                        Capsule().fill(amber).frame(width: 132, height: 5)
                    }
                }

                HStack(spacing: 5) {
                    Text("Earcons").font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                    Spacer()
                    ForEach(["Lock", "Go", "Abort"], id: \.self) { label in
                        Text(label).font(.system(size: 9.5, weight: .medium)).padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                }
            }

            inspectorBox("Activity", badge: "Auto", badgeColor: sky) {
                VStack(alignment: .leading, spacing: 7) {
                    eventRow(amber, "FRICTION 58% · UNSURE (brow)")
                    eventRow(sky, "LOCK · Run DB Migration")
                    eventRow(emerald, "COMMIT (long_blink) · Refactor")
                    eventRow(coral, "ABORT (head_shake) · Test")
                }
                Spacer(minLength: 4)
                HStack {
                    Text("Pause Bars").font(.system(size: 10, weight: .medium)).padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(Color.white.opacity(0.07)))
                    Spacer()
                    Text(":47777").font(.system(size: 9.5, design: .monospaced)).foregroundStyle(.white.opacity(0.32))
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func eventRow(_ c: Color, _ txt: String) -> some View {
        HStack(spacing: 7) {
            Circle().fill(c).frame(width: 5, height: 5)
            Text(txt).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.76)).lineLimit(1)
        }
    }

    private func inspectorBox<Content: View>(_ title: String, badge: String, badgeColor: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.86))
                Spacer()
                Text(badge).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(badgeColor).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(badgeColor.opacity(0.14)))
            }
            content()
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 15).fill(Color.white.opacity(0.05)).overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)))
    }
}

private struct IconHeroView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 58)
                .fill(LinearGradient(colors: [Color(red: 0.04, green: 0.055, blue: 0.082), Color(red: 0.075, green: 0.105, blue: 0.145)], startPoint: .top, endPoint: .bottom))
                .overlay(RadialGradient(colors: [emerald.opacity(0.32), .clear], center: .center, startRadius: 4, endRadius: 110))
                .overlay(RoundedRectangle(cornerRadius: 58).strokeBorder(Color.white.opacity(0.18), lineWidth: 3))
            Image(systemName: "viewfinder")
                .font(.system(size: 118, weight: .semibold))
                .foregroundStyle(emerald)
            Circle().fill(emerald).frame(width: 24, height: 24)
        }
        .frame(width: 256, height: 256)
    }
}

@MainActor
@main
struct RenderScreenshots {
    static func save(_ view: some View, to path: String, scale: CGFloat = 2.0) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            fputs("Failed to render \(path)\n", stderr)
            exit(1)
        }
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: url)
        print("Rendered \(path) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
    }

    static func main() throws {
        let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs/screenshots"
        try save(VisorShowcaseView(mode: .heroLocked), to: "\(outDir)/hero-flight-deck.png")
        try save(VisorShowcaseView(mode: .inspectorAmber), to: "\(outDir)/inspector-safe-lock.png")
        try save(VisorShowcaseView(mode: .calibration), to: "\(outDir)/calibration-flow.png")
        try save(IconHeroView(), to: "\(outDir)/visor-icon.png", scale: 2.0)
    }
}
