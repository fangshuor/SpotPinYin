import Foundation
import CoreServices

public struct AppScanner: Sendable {
    public static let proxyBundleIDPrefix = "io.github.spotpinyin.proxy."

    public init() {}

    public static func defaultApplicationDirectories(includeSystemApps: Bool, extraDirectories: [String] = []) -> [URL] {
        let homeApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        var paths: [String] = [
            "/Applications",
            "/Applications/Utilities",
            "/Applications/Setapp",
            homeApps.path
        ]
        if includeSystemApps {
            paths.append(contentsOf: [
                "/System/Applications",
                "/System/Applications/Utilities"
            ])
        }
        for extra in extraDirectories {
            let expanded = (extra as NSString).expandingTildeInPath
            if !paths.contains(expanded) {
                paths.append(expanded)
            }
        }
        return paths.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    public func scanInstalledApps(
        includeSystemApps: Bool = true,
        excludedOutputDirectory: URL? = nil,
        extraDirectories: [String] = []
    ) -> [DiscoveredApp] {
        let dirs = Self.defaultApplicationDirectories(
            includeSystemApps: includeSystemApps,
            extraDirectories: extraDirectories
        )
        return scan(directories: dirs, excludedOutputDirectory: excludedOutputDirectory)
    }

    public func scan(
        directories: [URL],
        excludedOutputDirectory: URL? = nil
    ) -> [DiscoveredApp] {
        let fm = FileManager.default
        let excludedPath = excludedOutputDirectory?.standardizedFileURL.resolvingSymlinksInPath().path

        var discovered: [DiscoveredApp] = []
        var seenCanonicalPaths = Set<String>()
        var seenBundleIDs = Set<String>()

        for dir in directories {
            guard let entries = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let resolved = entry.resolvingSymlinksInPath().standardizedFileURL
                if let excludedPath = excludedPath,
                   resolved.path == excludedPath || resolved.path.hasPrefix(excludedPath + "/") {
                    continue
                }

                guard entry.pathExtension.lowercased() == "app" else {
                    continue
                }

                guard seenCanonicalPaths.insert(resolved.path).inserted else {
                    continue
                }

                guard let app = inspectAppBundle(at: entry, resolvedURL: resolved) else {
                    continue
                }

                if app.bundleIdentifier.hasPrefix(Self.proxyBundleIDPrefix) {
                    continue
                }

                if seenBundleIDs.insert(app.bundleIdentifier).inserted {
                    discovered.append(app)
                }
            }
        }

        return discovered
    }

    public func inspectAppBundle(at url: URL, resolvedURL: URL? = nil) -> DiscoveredApp? {
        let fm = FileManager.default
        let resolved = resolvedURL ?? url.resolvingSymlinksInPath().standardizedFileURL
        // Prefer reading via `url` if `resolved` overshoots a macOS Cryptex firmlink (e.g. /Applications/Safari.app)
        let bundleRoot: URL
        if fm.fileExists(atPath: resolved.appendingPathComponent("Contents/Info.plist").path) {
            bundleRoot = resolved
        } else if fm.fileExists(atPath: url.appendingPathComponent("Contents/Info.plist").path) {
            bundleRoot = url
        } else {
            return nil
        }

        let infoPlistURL = bundleRoot.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let bundleID = (plist["CFBundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !bundleID.isEmpty else {
            return nil
        }

        let fsName = url.deletingPathExtension().lastPathComponent
        let plistName = (plist["CFBundleName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let plistDisplayName = (plist["CFBundleDisplayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let zhName = LocalizationReader.readSimplifiedChineseAppName(bundleURL: bundleRoot)
        let version = (plist["CFBundleShortVersionString"] as? String) ?? (plist["CFBundleVersion"] as? String)
        let iconFile = (plist["CFBundleIconFile"] as? String) ?? (plist["CFBundleIconName"] as? String)

        var altNames = (plist["CFBundleAlternateNames"] as? [String]) ?? []
        var spotlightDisplay = fsName

        if let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL)
            ?? MDItemCreateWithURL(kCFAllocatorDefault, bundleRoot as CFURL) {
            if let mdDisplay = MDItemCopyAttribute(mdItem, kMDItemDisplayName) as? String,
               !mdDisplay.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                spotlightDisplay = mdDisplay
            }
            if let mdAlts = MDItemCopyAttribute(mdItem, "kMDItemAlternateNames" as CFString) as? [String] {
                for alt in mdAlts where !altNames.contains(alt) {
                    altNames.append(alt)
                }
            }
        }

        let isSystem = resolved.path.hasPrefix("/System/") || bundleID.hasPrefix("com.apple.Safari")

        return DiscoveredApp(
            bundleURL: url,
            bundleIdentifier: bundleID,
            filesystemName: fsName,
            infoPlistName: plistName,
            infoPlistDisplayName: plistDisplayName,
            simplifiedChineseName: zhName,
            spotlightDisplayName: spotlightDisplay,
            version: version,
            iconFileName: iconFile,
            isSystemApp: isSystem,
            existingAlternateNames: altNames
        )
    }
}
