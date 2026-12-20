import Foundation

public struct ConfigStore: Sendable {
    public let configDirectory: URL
    public let configFileURL: URL
    public let manifestFileURL: URL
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
        self.manifestFileURL = resolvedConfigDir.appendingPathComponent("manifest.json")
        self.defaultOutputDirectory = defaultOutputDirectory
            ?? home.appendingPathComponent("Applications/SpotPinyin", isDirectory: true)
    }

    public func loadConfig() throws -> UserConfig {
        let fm = FileManager.default
        guard fm.fileExists(atPath: configFileURL.path) else {
            return UserConfig()
        }
        let data = try Data(contentsOf: configFileURL)
        let decoder = JSONDecoder()
        return try decoder.decode(UserConfig.self, from: data)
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
            return URL(fileURLWithPath: (cli as NSString).expandingTildeInPath, isDirectory: true)
        }
        if let configured = config.outputDirectory?.trimmingCharacters(in: .whitespacesAndNewlines), !configured.isEmpty {
            return URL(fileURLWithPath: (configured as NSString).expandingTildeInPath, isDirectory: true)
        }
        return defaultOutputDirectory
    }

    public func loadManifest(outputDirectory: URL) -> SyncManifest {
        let fm = FileManager.default
        guard fm.fileExists(atPath: manifestFileURL.path),
              let data = try? Data(contentsOf: manifestFileURL) else {
            return SyncManifest(outputDirectory: outputDirectory.path)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(SyncManifest.self, from: data) {
            return decoded
        }
        return SyncManifest(outputDirectory: outputDirectory.path)
    }

    public func saveManifest(_ manifest: SyncManifest) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: configDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(manifest)
        try data.write(to: manifestFileURL, options: .atomic)
    }
}
