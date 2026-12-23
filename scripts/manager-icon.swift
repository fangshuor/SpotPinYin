import AppKit

// Original tactile keycap + Chinese "拼" seal App Icon generator.
// Uses pure CoreGraphics / NSBezierPath geometry and standard system typography (zero SF Symbols,
// zero Apple Spotlight magnifying-glass motif) for full Apple App Store Guideline 5.2.5 compliance.
func chunk(_ type: String, _ bytes: Data) -> Data {
    let size = UInt32(bytes.count + 8).bigEndian
    return Data(type.utf8) + withUnsafeBytes(of: size) { Data($0) } + bytes
}

var icons = Data()
for (pixels, type) in [(16, "icp4"), (32, "icp5"), (64, "icp6"), (128, "ic07"),
                       (256, "ic08"), (512, "ic09"), (1024, "ic10")] {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
    let cg = NSGraphicsContext.current!.cgContext
    let factor = CGFloat(pixels) / 1024.0
    cg.scaleBy(x: factor, y: factor)

    // 1. Outer macOS squircle chassis (deep obsidian-slate mechanical key base)
    let outerRect = NSRect(x: 100, y: 100, width: 824, height: 824)
    let outerPath = NSBezierPath(roundedRect: outerRect, xRadius: 186, yRadius: 186)
    let baseTop = NSColor(srgbRed: 0.16, green: 0.18, blue: 0.26, alpha: 1.0)
    let baseBottom = NSColor(srgbRed: 0.08, green: 0.09, blue: 0.14, alpha: 1.0)
    NSGradient(starting: baseTop, ending: baseBottom)!.draw(in: outerPath, angle: -90)

    // Subtle rim highlight on outer chassis
    NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.12).setStroke()
    outerPath.lineWidth = 8
    outerPath.stroke()

    // 2. Inner raised tactile keycap face (warm cinnabar-coral to vermilion gradient)
    let capRect = NSRect(x: 158, y: 174, width: 708, height: 696)
    let capPath = NSBezierPath(roundedRect: capRect, xRadius: 146, yRadius: 146)
    let capTop = NSColor(srgbRed: 0.98, green: 0.38, blue: 0.24, alpha: 1.0)
    let capBottom = NSColor(srgbRed: 0.84, green: 0.15, blue: 0.28, alpha: 1.0)
    NSGradient(starting: capTop, ending: capBottom)!.draw(in: capPath, angle: -75)

    // Keycap top-edge specular highlight
    NSColor(srgbRed: 1.0, green: 0.86, blue: 0.80, alpha: 0.35).setStroke()
    capPath.lineWidth = 10
    capPath.stroke()

    // 3. Top-left Pinyin first-tone badge ("ā" macron bar + Latin 'a') on >= 64px icons
    if pixels >= 64 {
        let pillRect = NSRect(x: 216, y: 716, width: 176, height: 88)
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 44, yRadius: 44)
        NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.18).setFill()
        pillPath.fill()

        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 56, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        let badge = NSAttributedString(string: "pīn", attributes: badgeAttrs)
        let bSize = badge.size()
        badge.draw(at: NSPoint(x: pillRect.midX - bSize.width / 2, y: pillRect.midY - bSize.height / 2 + 2))
    }

    // 4. Primary bold "拼" glyph centered on the keycap
    let fontSize: CGFloat = pixels < 32 ? 470 : (pixels < 64 ? 430 : 372)
    let yCenter: CGFloat = pixels < 64 ? 520 : 478
    let glyphFont = NSFont(name: "PingFangSC-Semibold", size: fontSize)
        ?? NSFont.systemFont(ofSize: fontSize, weight: .bold)
    let glyph = NSAttributedString(string: "拼", attributes: [
        .font: glyphFont,
        .foregroundColor: NSColor.white
    ])
    let gSize = glyph.size()
    glyph.draw(at: NSPoint(x: 512 - gSize.width / 2, y: yCenter - gSize.height / 2))

    NSGraphicsContext.restoreGraphicsState()
    let pngData = bitmap.representation(using: .png, properties: [:])!
    if pixels == 1024 && CommandLine.arguments.count > 2 {
        try pngData.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    }
    icons += chunk(type, pngData)
}
try chunk("icns", icons).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
