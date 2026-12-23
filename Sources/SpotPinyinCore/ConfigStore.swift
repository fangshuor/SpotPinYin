import Foundation

public enum ConfigStoreError: LocalizedError {
    case corruptedConfig(path: String, reason: String)
    case corruptedManifest(path: String, reason: String)
    case unsafeOutputDirectory(path: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .corruptedConfig(let path, let reason):
            return "Configuration file at \(path) is corrupted and will not be overwritten automatically: \(reason)"
        case .corruptedManifest(let path, let reason):
            return "Manifest file at \(path) is corrupted; refusing automatic reset to protect existing proxies: \(reason)"
        case .unsafeOutputDirectory(let path, let reason):
            return "Refusing unsafe output directory '\(path)': \(reason)"
        }
    }
}

public struct ConfigStore: Sendable {
    public let configDirectory: URL
    public let configFileURL: URL
    /// Legacy single-manifest path (v0.1.0), used only for backward-compatible migration when its `outputDirectory` matches.
    public let legacyManifestFileURL: URL
    public let manifestsDirectory: URL
    public let locksDirectory: URL
    public let defaultOutputDirectory: URL

    public init(
        configDirectory: URL? = nil,
        defaultOutputDirectory: URL? = nil
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let resolvedConfigDir = configDirectory
            ?? home.appendingPathComponent(".config/spotpinyin", isDirectory: true)
        self.configDirectory = resolvedConfigDir
        self.configFileURL = resolvedConfigDir.appendingPathComponent("config.json")
        self.legacyManifestFileURL = resolvedConfigDir.appendingPathComponent("manifest.json")
        self.manifestsDirectory = resolvedConfigDir.appendingPathComponent("manifests", isDirectory: true)
        self.locksDirectory = resolvedConfigDir.appendingPathComponent("locks", isDirectory: true)
        self.defaultOutputDirectory = defaultOutputDirectory
            ?? (RuntimeEnvironment.isAppSandboxed
                ? resolvedConfigDir.appendingPathComponent("CoreSpotlightShortcuts", isDirectory: true)
                : home.appendingPathComponent("Applications/SpotPinyin", isDirectory: true))
    }

    public func loadConfig() throws -> UserConfig {
        let fm = FileManager.default
        guard fm.fileExists(atPath: configFileURL.path) else {
            return UserConfig()
        }
        let data: Data
        do {
            data = try Data(contentsOf: configFileURL)
        } catch {
            throw ConfigStoreError.corruptedConfig(path: configFileURL.path, reason: error.localizedDescription)
        }
        if data.isEmpty {
            throw ConfigStoreError.corruptedConfig(path: configFileURL.path, reason: "File is empty.")
        }
        do {
            return try JSONDecoder().decode(UserConfig.self, from: data)
        } catch {
            throw ConfigStoreError.corruptedConfig(path: configFileURL.path, reason: error.localizedDescription)
        }
    }

    public func saveConfig(_ config: UserConfig) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: configDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(config)
        try data.write(to: configFileURL, options: .atomic)
    }

    public func resolveOutputDirectory(config: UserConfig, cliOverride: String? = nil) -> URL {
        if let cli = cliOverride?.trimmingCharacters(in: .whitespacesAndNewlines), !cli.isEmpty {
            return URL(fileURLWithPath: (cli as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
        }
        if let configured = config.outputDirectory?.trimmingCharacters(in: .whitespacesAndNewlines), !configured.isEmpty {
            return URL(fileURLWithPath: (configured as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
        }
        return defaultOutputDirectory.standardizedFileURL
    }

    /// Validates that `outputDirectory` is a dedicated safe subdirectory, not a system/user root directory or symlink.
    public static func validateSafeOutputDirectory(_ url: URL) throws {
        let fm = FileManager.default
        let rawPath = url.standardizedFileURL.path
        if rawPath.isEmpty || rawPath == "/" {
            throw ConfigStoreError.unsafeOutputDirectory(path: rawPath, reason: "Cannot use root directory.")
        }

        // Reject redirected ancestors too, except the standard Darwin temporary-directory aliases.
        var ancestor = url.standardizedFileURL.deletingLastPathComponent()
        while ancestor.path != "/" && !ancestor.path.isEmpty {
            if !["/tmp", "/var", "/etc"].contains(ancestor.path), ProxyGenerator.isSymbolicLink(at: ancestor) {
                throw ConfigStoreError.unsafeOutputDirectory(path: rawPath, reason: "Symbolic link in output path.")
            }
            ancestor.deleteLastPathComponent()
        }

        // Reject symbolic link output directories
        if let attrs = try? fm.attributesOfItem(atPath: rawPath),
           let fileType = attrs[.type] as? FileAttributeType,
           fileType == .typeSymbolicLink {
            throw ConfigStoreError.unsafeOutputDirectory(path: rawPath, reason: "Output directory must not be a symbolic link.")
        }

        let canonical = Self.canonicalDirectoryPath(url)
        let home = Self.canonicalDirectoryPath(fm.homeDirectoryForCurrentUser)

        let forbiddenExactPaths: Set<String> = [
            "/",
            "/Applications",
            "/Applications/Utilities",
            "/Applications/Setapp",
            "/System",
            "/Library",
            "/Users",
            "/usr",
            "/bin",
            "/sbin",
            "/etc",
            "/var",
            "/private",
            home,
            "\(home)/Applications",
            "\(home)/Desktop",
            "\(home)/Documents",
            "\(home)/Downloads",
            "\(home)/Library"
        ]

        if forbiddenExactPaths.contains(where: { $0.caseInsensitiveCompare(canonical) == .orderedSame })
            || canonical.split(separator: "/").contains(where: { $0.lowercased().hasSuffix(".app") }) {
            throw ConfigStoreError.unsafeOutputDirectory(
                path: rawPath,
                reason: "Cannot use top-level system or user directory directly; choose a dedicated subfolder such as ~/Applications/SpotPinyin."
            )
        }

        if canonical.lowercased().hasPrefix("/system/") {
            throw ConfigStoreError.unsafeOutputDirectory(path: rawPath, reason: "Cannot write inside /System.")
        }
    }

    /// Returns the isolated manifest file URL corresponding specifically to `outputDirectory`.
    public func manifestFileURL(for outputDirectory: URL) -> URL {
        let key = StringHelpers.fnv1aHex(Self.canonicalDirectoryPath(outputDirectory))
        return manifestsDirectory.appendingPathComponent("manifest-\(key).json")
    }

    /// Returns the lock file URL corresponding specifically to `outputDirectory`.
    public func lockFileURL(for outputDirectory: URL) -> URL {
        let key = StringHelpers.fnv1aHex(Self.canonicalDirectoryPath(outputDirectory))
        return locksDirectory.appendingPathComponent("lock-\(key).lock")
    }

    /// Loads the isolated manifest for `outputDirectory`.
    /// Never silently swallows corruption, and never leaks manifest entries belonging to a different `outputDirectory`.
    public func loadManifest(outputDirectory: URL) throws -> SyncManifest {
        let fm = FileManager.default
        let canonicalOut = Self.canonicalDirectoryPath(outputDirectory)
        let isolatedURL = manifestFileURL(for: outputDirectory)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        func checked(_ manifest: SyncManifest, at url: URL) throws -> SyncManifest {
            guard (1...SyncManifest.currentVersion).contains(manifest.version),
                  Self.canonicalDirectoryPath(URL(fileURLWithPath: manifest.outputDirectory)) == canonicalOut,
                  manifest.proxies.allSatisfy({ key, record in
                      let proxy = URL(fileURLWithPath: record.proxyBundlePath).standardizedFileURL
                      return key == record.targetBundleIdentifier
                          && proxy.lastPathComponent == record.proxyBundleName + ".app"
                          && Self.canonicalDirectoryPath(proxy.deletingLastPathComponent()) == canonicalOut
                  }) else {
                throw ConfigStoreError.corruptedManifest(path: url.path, reason: "Invalid version, output directory or proxy record.")
            }
            return manifest
        }

        if fm.fileExists(atPath: isolatedURL.path) {
            let data: Data
            do {
                data = try Data(contentsOf: isolatedURL)
            } catch {
                throw ConfigStoreError.corruptedManifest(path: isolatedURL.path, reason: error.localizedDescription)
            }
            if data.isEmpty {
                throw ConfigStoreError.corruptedManifest(path: isolatedURL.path, reason: "Manifest file is empty.")
            }
            do {
                return try checked(decoder.decode(SyncManifest.self, from: data), at: isolatedURL)
            } catch {
                throw ConfigStoreError.corruptedManifest(path: isolatedURL.path, reason: error.localizedDescription)
            }
        }

        // Backward-compatible check of legacy single-file manifest.json:
        // Only adopt it if its recorded outputDirectory canonically matches `outputDirectory`.
        if fm.fileExists(atPath: legacyManifestFileURL.path) {
            let data: Data
            do {
                data = try Data(contentsOf: legacyManifestFileURL)
            } catch {
                throw ConfigStoreError.corruptedManifest(path: legacyManifestFileURL.path, reason: error.localizedDescription)
            }
            if data.isEmpty {
                throw ConfigStoreError.corruptedManifest(path: legacyManifestFileURL.path, reason: "Manifest file is empty.")
            }
            let legacy: SyncManifest
            do {
                legacy = try decoder.decode(SyncManifest.self, from: data)
            } catch {
                throw ConfigStoreError.corruptedManifest(path: legacyManifestFileURL.path, reason: error.localizedDescription)
            }
            let legacyCanonical = Self.canonicalDirectoryPath(URL(fileURLWithPath: legacy.outputDirectory, isDirectory: true))
            if legacyCanonical == canonicalOut {
                return try checked(legacy, at: legacyManifestFileURL)
            }
        }

        return SyncManifest(outputDirectory: outputDirectory.standardizedFileURL.path)
    }

    public func saveManifest(_ manifest: SyncManifest, for outputDirectory: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: manifestsDirectory, withIntermediateDirectories: true)
        let isolatedURL = manifestFileURL(for: outputDirectory)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(manifest)
        try data.write(to: isolatedURL, options: .atomic)

        // Remove legacy manifest.json once migrated for the same directory so state stays clean
        if fm.fileExists(atPath: legacyManifestFileURL.path),
           let legacyData = try? Data(contentsOf: legacyManifestFileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let legacy = try? decoder.decode(SyncManifest.self, from: legacyData),
               Self.canonicalDirectoryPath(URL(fileURLWithPath: legacy.outputDirectory, isDirectory: true)) == Self.canonicalDirectoryPath(outputDirectory) {
                try fm.removeItem(at: legacyManifestFileURL)
            }
        }
    }

    public func deleteManifest(for outputDirectory: URL) throws {
        let fm = FileManager.default
        let isolatedURL = manifestFileURL(for: outputDirectory)
        if fm.fileExists(atPath: isolatedURL.path) {
            try fm.removeItem(at: isolatedURL)
        }
        if fm.fileExists(atPath: legacyManifestFileURL.path),
           let legacyData = try? Data(contentsOf: legacyManifestFileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let legacy = try? decoder.decode(SyncManifest.self, from: legacyData),
               Self.canonicalDirectoryPath(URL(fileURLWithPath: legacy.outputDirectory, isDirectory: true)) == Self.canonicalDirectoryPath(outputDirectory) {
                try fm.removeItem(at: legacyManifestFileURL)
            }
        }
    }

    public static func canonicalDirectoryPath(_ url: URL) -> String {
        let standardized = url.standardizedFileURL
        if FileManager.default.fileExists(atPath: standardized.path) {
            return standardized.resolvingSymlinksInPath().standardizedFileURL.path
        }
        // Resolve parent symlinks (e.g. /var -> /private/var on macOS!) even before child dir is created
        let parent = standardized.deletingLastPathComponent()
        guard parent.path != standardized.path else { return standardized.path }
        return URL(fileURLWithPath: canonicalDirectoryPath(parent), isDirectory: true)
            .appendingPathComponent(standardized.lastPathComponent, isDirectory: true).path
    }
}
