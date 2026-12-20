import Foundation
import AppKit
import ImageIO
import UniformTypeIdentifiers

public enum IconExtractor {
    /// Extracts or renders the target application's icon into `destinationICNS` (`AppIcon.icns`).
    @discardableResult
    public static func copyOrRenderIcon(from sourceAppURL: URL, iconHint: String?, to destinationICNS: URL) -> Bool {
        let fm = FileManager.default
        let resolvedApp = sourceAppURL.resolvingSymlinksInPath()
        let resourcesDir = resolvedApp.appendingPathComponent("Contents/Resources", isDirectory: true)

        // 1. Direct .icns copy if present in Contents/Resources
        if let icnsSource = locateICNSFile(in: resourcesDir, hint: iconHint) {
            do {
                if fm.fileExists(atPath: destinationICNS.path) {
                    try fm.removeItem(at: destinationICNS)
                }
                try fm.copyItem(at: icnsSource, to: destinationICNS)
                return true
            } catch {
                // Fall through to NSWorkspace rendering
            }
        }

        // 2. Fallback: Render icon via NSWorkspace (handles Assets.car / Liquid Glass icons) into .icns
        return renderWorkspaceIconToICNS(forAppAt: resolvedApp, destinationICNS: destinationICNS)
    }

    private static func locateICNSFile(in resourcesDir: URL, hint: String?) -> URL? {
        let fm = FileManager.default

        if let rawHint = hint?.trimmingCharacters(in: .whitespacesAndNewlines), !rawHint.isEmpty {
            let candidates: [String]
            if rawHint.lowercased().hasSuffix(".icns") {
                candidates = [rawHint]
            } else {
                candidates = ["\(rawHint).icns", rawHint]
            }
            for candidate in candidates {
                let fileURL = resourcesDir.appendingPathComponent(candidate)
                if fm.fileExists(atPath: fileURL.path) {
                    return fileURL
                }
            }
        }

        // Fallback: first .icns in Contents/Resources if hint missed
        if let files = try? fm.contentsOfDirectory(at: resourcesDir, includingPropertiesForKeys: nil) {
            if let appIcon = files.first(where: { $0.lastPathComponent.lowercased() == "appicon.icns" }) {
                return appIcon
            }
            if let anyICNS = files.first(where: { $0.pathExtension.lowercased() == "icns" }) {
                return anyICNS
            }
        }
        return nil
    }

    private static func renderWorkspaceIconToICNS(forAppAt appURL: URL, destinationICNS: URL) -> Bool {
        let icon = NSWorkspace.shared.icon(forFile: appURL.path)
        let sizes = [16, 32, 64, 128, 256, 512, 1024]

        guard let dest = CGImageDestinationCreateWithURL(
            destinationICNS as CFURL,
            UTType.icns.identifier as CFString,
            sizes.count,
            nil
        ) else {
            return false
        }

        var addedCount = 0
        for px in sizes {
            var rect = NSRect(x: 0, y: 0, width: px, height: px)
            if let cgImage = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                CGImageDestinationAddImage(dest, cgImage, nil)
                addedCount += 1
            }
        }

        guard addedCount > 0 else { return false }
        return CGImageDestinationFinalize(dest)
    }
}
