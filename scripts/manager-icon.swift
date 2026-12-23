import AppKit
import Foundation

// Original tactile keycap + Chinese "拼" seal App Icon generator.
// Uses pure CoreGraphics / NSBezierPath geometry and standard system typography (zero SF Symbols,
// zero Apple Spotlight magnifying-glass motif) for full Apple App Store Guideline 5.2.5 compliance.
//
// Usage:
//   swift manager-icon.swift <out.icns> [preview-1024.png] [AppIcon.xcassets-dir]
func chunk(_ type: String, _ bytes: Data) -> Data {
    let size = UInt32(bytes.count + 8).bigEndian
    return Data(type.utf8) + withUnsafeBytes(of: size) { Data($0) } + bytes
}

func renderPNG(pixels: Int) -> Data {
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

    NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.12).setStroke()
    outerPath.lineWidth = 8
    outerPath.stroke()

    // 2. Inner raised tactile keycap face (warm cinnabar-coral to vermilion gradient)
    let capRect = NSRect(x: 158, y: 174, width: 708, height: 696)
    let capPath = NSBezierPath(roundedRect: capRect, xRadius: 146, yRadius: 146)
    let capTop = NSColor(srgbRed: 0.98, green: 0.38, blue: 0.24, alpha: 1.0)
    let capBottom = NSColor(srgbRed: 0.84, green: 0.15, blue: 0.28, alpha: 1.0)
    NSGradient(starting: capTop, ending: capBottom)!.draw(in: capPath, angle: -75)

    NSColor(srgbRed: 1.0, green: 0.86, blue: 0.80, alpha: 0.35).setStroke()
    capPath.lineWidth = 10
    capPath.stroke()

    // 3. Top-left Pinyin first-tone badge ("pīn") on >= 64px icons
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
    return bitmap.representation(using: .png, properties: [:])!
}

var pngCache: [Int: Data] = [:]
func cachedPNG(_ px: Int) -> Data {
    if let existing = pngCache[px] { return existing }
    let d = renderPNG(pixels: px)
    pngCache[px] = d
    return d
}

var icons = Data()
for (pixels, type) in [(16, "icp4"), (32, "icp5"), (64, "icp6"), (128, "ic07"),
                       (256, "ic08"), (512, "ic09"), (1024, "ic10")] {
    icons += chunk(type, cachedPNG(pixels))
}
try chunk("icns", icons).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))

if CommandLine.arguments.count > 2 && !CommandLine.arguments[2].isEmpty {
    try cachedPNG(1024).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}

if CommandLine.arguments.count > 3 && !CommandLine.arguments[3].isEmpty {
    let xcassetsURL = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
    let iconsetURL = xcassetsURL.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
    try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

    let specs: [(pt: Int, scale: Int, px: Int, file: String)] = [
        (16, 1, 16, "icon_16x16.png"),
        (16, 2, 32, "icon_16x16@2x.png"),
        (32, 1, 32, "icon_32x32.png"),
        (32, 2, 64, "icon_32x32@2x.png"),
        (128, 1, 128, "icon_128x128.png"),
        (128, 2, 256, "icon_128x128@2x.png"),
        (256, 1, 256, "icon_256x256.png"),
        (256, 2, 512, "icon_256x256@2x.png"),
        (512, 1, 512, "icon_512x512.png"),
        (512, 2, 1024, "icon_512x512@2x.png")
    ]
    var imagesJSON: [[String: String]] = []
    for s in specs {
        try cachedPNG(s.px).write(to: iconsetURL.appendingPathComponent(s.file))
        imagesJSON.append([
            "idiom": "mac",
            "size": "\(s.pt)x\(s.pt)",
            "scale": "\(s.scale)x",
            "filename": s.file
        ])
    }
    let contents: [String: Any] = [
        "images": imagesJSON,
        "info": ["version": 1, "author": "xcode"]
    ]
    let jsonData = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    try jsonData.write(to: iconsetURL.appendingPathComponent("Contents.json"))
}
