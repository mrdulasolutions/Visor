import SwiftUI
import AppKit

/// Generates an exact 1280x640 (2:1) GitHub Social Preview card for Visor.
private let emerald = Color(red: 0.20, green: 0.85, blue: 0.65)
private let sky = Color(red: 0.28, green: 0.76, blue: 0.99)
private let amber = Color(red: 0.96, green: 0.67, blue: 0.16)

private struct SocialCardView: View {
    var body: some View {
        ZStack {
            // Deep obsidian studio backdrop
            LinearGradient(
                colors: [
                    Color(red: 0.035, green: 0.048, blue: 0.072),
                    Color(red: 0.048, green: 0.068, blue: 0.098),
                    Color(red: 0.032, green: 0.052, blue: 0.074)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Ambient radial blooms
            RadialGradient(
                colors: [emerald.opacity(0.24), .clear],
                center: UnitPoint(x: 0.76, y: 0.44),
                startRadius: 20,
                endRadius: 430
            )
            RadialGradient(
                colors: [sky.opacity(0.14), .clear],
                center: UnitPoint(x: 0.16, y: 0.18),
                startRadius: 10,
                endRadius: 340
            )

            // Subtle precision dot/reticle grid in background
            Canvas { ctx, size in
                let step: CGFloat = 32
                var x: CGFloat = 16
                while x < size.width {
                    var y: CGFloat = 16
                    while y < size.height {
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)), with: .color(.white.opacity(0.045)))
                        y += step
                    }
                    x += step
                }
            }

            HStack(spacing: 36) {
                // Left: Brand, Title, Value Prop, Attribution
                VStack(alignment: .leading, spacing: 0) {
                    // Emblem + badge
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18)
                                .fill(
                                    LinearGradient(
                                        colors: [Color(red: 0.05, green: 0.07, blue: 0.11), Color(red: 0.08, green: 0.12, blue: 0.16)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18)
                                        .strokeBorder(
                                            LinearGradient(colors: [emerald.opacity(0.65), Color.white.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                            lineWidth: 1.5
                                        )
                                )
                                .frame(width: 68, height: 68)
                                .shadow(color: emerald.opacity(0.28), radius: 22, y: 6)

                            Image(systemName: "viewfinder")
                                .font(.system(size: 32, weight: .semibold))
                                .foregroundStyle(emerald)
                            Circle()
                                .fill(emerald)
                                .frame(width: 7, height: 7)
                        }

                        Text("macOS · VisorKit SDK · MCP")
                            .font(.system(size: 15, weight: .semibold))
                            .tracking(0.3)
                            .foregroundStyle(emerald)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(emerald.opacity(0.12))
                                    .overlay(Capsule().strokeBorder(emerald.opacity(0.38), lineWidth: 1))
                            )
                    }

                    Spacer().frame(height: 28)

                    Text("Visor")
                        .font(.system(size: 86, weight: .bold))
                        .tracking(-2.8)
                        .foregroundStyle(.white)

                    Spacer().frame(height: 12)

                    Text("Hands-free AI control\nright off your Mac.")
                        .font(.system(size: 32, weight: .medium))
                        .lineSpacing(4)
                        .tracking(-0.6)
                        .foregroundStyle(.white.opacity(0.76))

                    Spacer().frame(height: 26)

                    // Crisp 3-primitive strip
                    HStack(spacing: 10) {
                        pill("Turn to lock", emerald)
                        pill("Slow blink", sky)
                        pill("Friction safe-lock", amber)
                    }

                    Spacer()

                    // Quiet legal / repo footer
                    HStack(spacing: 10) {
                        Text("Carolina SI / AI")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.72))
                        Text("·")
                            .foregroundStyle(.white.opacity(0.3))
                        Text("Apache 2.0")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.48))
                        Text("·")
                            .foregroundStyle(.white.opacity(0.3))
                        Text("100% On-Device")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.48))
                    }
                }
                .frame(maxWidth: 600, alignment: .leading)

                Spacer(minLength: 10)

                // Right: Layered spatial glass card preview
                ZStack {
                    // Back amber safe-lock card
                    miniCard(
                        icon: "cylinder.split.1x2",
                        title: "Run DB Migration",
                        subtitle: "prod-replica · drop legacy",
                        badgeText: "Safe-Lock",
                        badgeIcon: "lock.fill",
                        footer: "Relax brow to unlock commit",
                        accent: amber,
                        progress: 0.28
                    )
                    .offset(x: 42, y: 136)
                    .rotationEffect(.degrees(2.2))
                    .opacity(0.95)

                    // Front hero emerald locked card
                    miniCard(
                        icon: "chevron.left.forwardslash.chevron.right",
                        title: "Apply Refactor Diff",
                        subtitle: "auth/session.swift · +18 / -9",
                        badgeText: "Locked",
                        badgeIcon: "viewfinder",
                        footer: "Slow blink to approve",
                        accent: emerald,
                        progress: 0.72
                    )
                    .offset(x: -18, y: -112)
                    .rotationEffect(.degrees(-1.8))
                    .shadow(color: emerald.opacity(0.24), radius: 34, y: 16)
                }
                .frame(width: 470, height: 500)
            }
            .padding(.horizontal, 64)
            .padding(.vertical, 52)

            // Subtle outer vignette hairline
            RoundedRectangle(cornerRadius: 0)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        }
        .frame(width: 1280, height: 640)
        .foregroundStyle(.white)
    }

    private func pill(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.86))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.06))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.11), lineWidth: 0.8))
        )
    }

    private func miniCard(
        icon: String,
        title: String,
        subtitle: String,
        badgeText: String,
        badgeIcon: String,
        footer: String,
        accent: Color,
        progress: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(accent.opacity(0.20))
                        .frame(width: 42, height: 42)
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(accent)
                }
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: badgeIcon).font(.system(size: 11, weight: .semibold))
                    Text(badgeText).font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Capsule().fill(accent.opacity(0.16)))
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.54))
            }

            Spacer(minLength: 4)

            VStack(alignment: .leading, spacing: 7) {
                Text(footer)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(accent)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule().fill(accent.opacity(0.9)).frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 6)
            }
        }
        .padding(24)
        .frame(width: 390, height: 222)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 22)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.082, green: 0.104, blue: 0.142).opacity(0.96), Color(red: 0.056, green: 0.072, blue: 0.102).opacity(0.98)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                RadialGradient(colors: [accent.opacity(0.20), .clear], center: .top, startRadius: 6, endRadius: 210)
                    .clipShape(RoundedRectangle(cornerRadius: 22))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(
                    LinearGradient(colors: [accent.opacity(0.92), accent.opacity(0.26)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.6
                )
        )
        .shadow(color: .black.opacity(0.5), radius: 28, y: 14)
    }
}

@MainActor
@main
struct RenderSocialCard {
    static func main() throws {
        let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs/screenshots/social-card.png"
        let renderer = ImageRenderer(content: SocialCardView())
        renderer.scale = 1.0 // exact 1280x640 pixels for GitHub Social Preview
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            fputs("Failed to render social card\n", stderr)
            exit(1)
        }
        let url = URL(fileURLWithPath: outPath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: url)
        print("Rendered \(outPath) (\(rep.pixelsWide)x\(rep.pixelsHigh), \(png.count) bytes)")
    }
}
