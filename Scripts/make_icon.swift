import AppKit
import CoreGraphics
import Foundation

/// Generates a sleek obsidian-glass Visor viewfinder app icon directly as a valid macOS .icns file.
guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make_icon <output.icns>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS icon inset squircle
    let pad = s * 0.08
    let rect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let radius = rect.width * 0.225
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Subtle dark obsidian gradient fill
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        CGColor(red: 0.04, green: 0.055, blue: 0.082, alpha: 1.0),
        CGColor(red: 0.075, green: 0.105, blue: 0.145, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: s * 0.5, y: rect.minY), end: CGPoint(x: s * 0.5, y: rect.maxY), options: [])
    }

    // Soft emerald radial glow in center
    let glowColors = [
        CGColor(red: 0.18, green: 0.86, blue: 0.65, alpha: 0.30),
        CGColor(red: 0.18, green: 0.86, blue: 0.65, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        let center = CGPoint(x: s * 0.5, y: s * 0.5)
        ctx.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: s * 0.36, options: [])
    }
    ctx.restoreGState()

    // Specular glass edge stroke
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
    ctx.setLineWidth(max(1, s * 0.014))
    ctx.strokePath()
    ctx.restoreGState()

    // Crisp viewfinder corner brackets
    let bPad = s * 0.28
    let bx = bPad
    let by = bPad
    let bw = s - bPad * 2
    let bh = s - bPad * 2
    let len = bw * 0.28
    let lineW = max(1.5, s * 0.055)

    ctx.setStrokeColor(CGColor(red: 0.22, green: 0.88, blue: 0.67, alpha: 0.98))
    ctx.setLineWidth(lineW)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    let brackets = CGMutablePath()
    // bottom-left
    brackets.move(to: CGPoint(x: bx, y: by + len))
    brackets.addLine(to: CGPoint(x: bx, y: by))
    brackets.addLine(to: CGPoint(x: bx + len, y: by))
    // bottom-right
    brackets.move(to: CGPoint(x: bx + bw - len, y: by))
    brackets.addLine(to: CGPoint(x: bx + bw, y: by))
    brackets.addLine(to: CGPoint(x: bx + bw, y: by + len))
    // top-right
    brackets.move(to: CGPoint(x: bx + bw, y: by + bh - len))
    brackets.addLine(to: CGPoint(x: bx + bw, y: by + bh))
    brackets.addLine(to: CGPoint(x: bx + bw - len, y: by + bh))
    // top-left
    brackets.move(to: CGPoint(x: bx + len, y: by + bh))
    brackets.addLine(to: CGPoint(x: bx, y: by + bh))
    brackets.addLine(to: CGPoint(x: bx, y: by + bh - len))

    ctx.addPath(brackets)
    ctx.strokePath()

    // Luminous center lock dot
    let dotR = s * 0.068
    ctx.setFillColor(CGColor(red: 0.22, green: 0.88, blue: 0.67, alpha: 1.0))
    ctx.fillEllipse(in: CGRect(x: s * 0.5 - dotR, y: s * 0.5 - dotR, width: dotR * 2, height: dotR * 2))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

// macOS .icns chunk types mapped to PNG pixel sizes.
let chunks: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),   // 16@2x
    ("ic12", 64),   // 32@2x
    ("ic13", 256),  // 128@2x
    ("ic14", 512)   // 256@2x
]

var body = Data()
func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    data.append(Data(bytes: &be, count: 4))
}

for (tag, size) in chunks {
    if let png = renderIcon(size: size) {
        body.append(tag.data(using: .ascii)!)
        appendUInt32BE(&body, UInt32(8 + png.count))
        body.append(png)
    }
}

var icns = Data()
icns.append("icns".data(using: .ascii)!)
appendUInt32BE(&icns, UInt32(8 + body.count))
icns.append(body)

let outputURL = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outputURL)
print("Wrote \(outputPath) (\(icns.count) bytes)")
