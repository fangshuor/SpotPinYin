import Foundation
import CoreServices

public struct AppScanner: Sendable {
    public static let proxyBundleIDPrefix = "io.github.spotpinyin.proxy."

    private static let skippedDirectoryExtensions: Set<String> = [
        "framework", "bundle", "plugin", "qlgenerator", "appex",
        "xpc", "kext", "saver", "prefpane", "mdimporter", "dsym",
        "playground", "xcodeproj", "xcworkspace", "photoslibrary"
    ]

    private static let skippedDirectoryNamesLower: Set<String> = [
        "contents", "frameworks", "helpers", "plugins", "resources",
        "library", "documentation", "node_modules", "__macosx", "trash"
    ]

    private let scanRoots: [URL]?
    public init() { scanRoots = nil }
    init(scanRoots: [URL]) { self.scanRoots = scanRoots }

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
                "/Applications/Safari.app",
                "/System/Cryptexes/App/System/Applications",
                "/System/Applications",
                "/System/Applications/Utilities",
                "/System/Library/CoreServices/Finder.app",
                "/System/Library/CoreServices/Applications"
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
        maxDepth: Int = 2,
        excludedOutputDirectory: URL? = nil,
        extraDirectories: [String] = []
    ) -> [DiscoveredApp] {
        let dirs = scanRoots ?? Self.defaultApplicationDirectories(
            includeSystemApps: includeSystemApps,
            extraDirectories: extraDirectories
        )
        return scan(directories: dirs, maxDepth: maxDepth, excludedOutputDirectory: excludedOutputDirectory)
    }

    public func scan(
        directories: [URL],
        maxDepth: Int = 2,
        excludedOutputDirectory: URL? = nil
    ) -> [DiscoveredApp] {
        let fm = FileManager.default
        let clampedMaxDepth = max(0, min(5, maxDepth))
        let excludedPath = excludedOutputDirectory.map { ConfigStore.canonicalDirectoryPath($0) }

        var discovered: [DiscoveredApp] = []
        var seenCanonicalAppPaths = Set<String>()
        var visitedDirectories = Set<String>()
        var seenBundleIDs = Set<String>()

        func recordAppBundle(_ entry: URL) {
            let resolved = entry.resolvingSymlinksInPath().standardizedFileURL
            if let excludedPath = excludedPath,
               resolved.path == excludedPath || resolved.path.hasPrefix(excludedPath + "/") {
                return
            }

            let dedupPathKey = fm.fileExists(atPath: resolved.appendingPathComponent("Contents/Info.plist").path)
                ? resolved.path
                : entry.standardizedFileURL.path
            guard seenCanonicalAppPaths.insert(dedupPathKey).inserted else {
                return
            }

            guard let app = inspectAppBundle(at: entry, resolvedURL: resolved) else {
                return
            }
            if app.bundleIdentifier.hasPrefix(Self.proxyBundleIDPrefix) {
                return
            }
            if seenBundleIDs.insert(app.bundleIdentifier).inserted {
                discovered.append(app)
            }
        }

        func scanDirectory(_ dir: URL, depth: Int) {
            if dir.pathExtension.lowercased() == "app" {
                recordAppBundle(dir)
                return
            }
            let canonicalDir = ConfigStore.canonicalDirectoryPath(dir)
            if let excludedPath = excludedPath,
               canonicalDir == excludedPath || canonicalDir.hasPrefix(excludedPath + "/") {
                return
            }
            guard visitedDirectories.insert(canonicalDir).inserted else {
                return
            }

            guard let entries = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                return
            }

            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = entry.lastPathComponent
                guard !name.hasPrefix(".") else { continue }

                let ext = entry.pathExtension.lowercased()
                if ext == "app" {
                    recordAppBundle(entry)
                    // Never descend inside an .app bundle!
                    continue
                }

                // Bounded recursion into plain organizer directories (e.g. /Applications/JetBrains/IntelliJ IDEA.app)
                guard depth < clampedMaxDepth else { continue }
                if !ext.isEmpty && Self.skippedDirectoryExtensions.contains(ext) {
                    continue
                }
                if Self.skippedDirectoryNamesLower.contains(name.lowercased()) {
                    continue
                }

                // Do not recurse through directory symlinks (avoids symlink loops & unintended traversal)
                if ProxyGenerator.isSymbolicLink(at: entry) {
                    continue
                }

                var isDir: ObjCBool = false
                if fm.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue {
                    scanDirectory(entry, depth: depth + 1)
                }
            }
        }

        for rootDir in directories {
            scanDirectory(rootDir, depth: 0)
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

        // Reject non-application plugin/framework bundle types (note: macOS /System/Applications/Passwords.app uses "XPC!")
        let rejectedPackageTypes: Set<String> = ["BNDL", "FMWK", "KEXT"]
        if let pkgType = (plist["CFBundlePackageType"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           rejectedPackageTypes.contains(pkgType.uppercased()) {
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

        let isSystem = resolved.path.hasPrefix("/System/") || bundleID == "com.apple.Safari"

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
