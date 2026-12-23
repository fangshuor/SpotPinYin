import Foundation

public enum ProxyNamingStyle: String, Codable, CaseIterable, Sendable {
    /// Smart duplicate reduction:
    /// - If the original app is already indexed in Chinese (e.g. `哔哩哔哩`), names the proxy in TitleCase Pinyin (`Bilibili.app`) and omits the exact Chinese title from alternate names.
    /// - If the original app is indexed in English (e.g. `WeChat` or `Activity Monitor` on English macOS), names the proxy in Chinese (`微信.app`, `活动监视器.app`).
    case auto
    /// Always name proxy bundles using TitleCase Pinyin (e.g. `Bilibili.app`, `Weixin.app`).
    case pinyin
    /// Always name proxy bundles using the Chinese display name (e.g. `哔哩哔哩.app`, `微信.app`).
    case chinese
}

public struct DiscoveredApp: Equatable, Codable, Sendable {
    public let bundleURL: URL
    public let bundleIdentifier: String
    public let filesystemName: String
    public let infoPlistName: String?
    public let infoPlistDisplayName: String?
    public let simplifiedChineseName: String?
    /// The actual `kMDItemDisplayName` currently indexed by macOS Spotlight for this bundle.
    public let spotlightDisplayName: String
    public let version: String?
    public let iconFileName: String?
    public let isSystemApp: Bool
    public let existingAlternateNames: [String]

    public init(
        bundleURL: URL,
        bundleIdentifier: String,
        filesystemName: String,
        infoPlistName: String?,
        infoPlistDisplayName: String?,
        simplifiedChineseName: String?,
        spotlightDisplayName: String,
        version: String?,
        iconFileName: String?,
        isSystemApp: Bool,
        existingAlternateNames: [String]
    ) {
        self.bundleURL = bundleURL
        self.bundleIdentifier = bundleIdentifier
        self.filesystemName = filesystemName
        self.infoPlistName = infoPlistName
        self.infoPlistDisplayName = infoPlistDisplayName
        self.simplifiedChineseName = simplifiedChineseName
        self.spotlightDisplayName = spotlightDisplayName
        self.version = version
        self.iconFileName = iconFileName
        self.isSystemApp = isSystemApp
        self.existingAlternateNames = existingAlternateNames
    }

    /// Best Chinese name available for Pinyin conversion, if any.
    public var effectiveChineseName: String? {
        let candidates: [String?] = [
            simplifiedChineseName,
            infoPlistDisplayName,
            infoPlistName,
            spotlightDisplayName,
            filesystemName
        ]
        for candidate in candidates {
            if let text = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty,
               StringHelpers.containsChinese(text) {
                return text
            }
        }
        return BuiltinDictionary.fallbackChineseName(forBundleIdentifier: bundleIdentifier)
    }
}

public struct PinyinConversionResult: Equatable, Codable, Sendable {
    public let sourceText: String
    public let normalizedSimplifiedText: String
    public let syllables: [String]
    public let fullPinyin: String
    public let spacedPinyin: String
    public let initials: String
    public let prefixes: [String]
    public let pureChineseFullPinyin: String?
    public let pureChineseInitials: String?
    public let hybridAliases: [String]
    public let dictionaryAliases: [String]

    public init(
        sourceText: String,
        normalizedSimplifiedText: String? = nil,
        syllables: [String],
        fullPinyin: String,
        spacedPinyin: String,
        initials: String,
        prefixes: [String],
        pureChineseFullPinyin: String?,
        pureChineseInitials: String?,
        hybridAliases: [String] = [],
        dictionaryAliases: [String]
    ) {
        self.sourceText = sourceText
        self.normalizedSimplifiedText = normalizedSimplifiedText ?? sourceText
        self.syllables = syllables
        self.fullPinyin = fullPinyin
        self.spacedPinyin = spacedPinyin
        self.initials = initials
        self.prefixes = prefixes
        self.pureChineseFullPinyin = pureChineseFullPinyin
        self.pureChineseInitials = pureChineseInitials
        self.hybridAliases = hybridAliases
        self.dictionaryAliases = dictionaryAliases
    }

    public var titleCasePinyin: String {
        guard let first = fullPinyin.first else { return "" }
        return String(first).uppercased() + fullPinyin.dropFirst().lowercased()
    }
}

public struct AppAliasPlan: Equatable, Codable, Sendable {
    public let app: DiscoveredApp
    public let chineseName: String
    public let proxyBundleName: String
    public let proxyBundleIdentifier: String
    public let fullPinyin: String
    public let initials: String
    public let alternateNames: [String]
    public let userAliases: [String]
    public let isEnglishIMEBridgeOnly: Bool
    public let fingerprint: String

    public init(
        app: DiscoveredApp,
        chineseName: String,
        proxyBundleName: String,
        proxyBundleIdentifier: String,
        fullPinyin: String,
        initials: String,
        alternateNames: [String],
        userAliases: [String],
        isEnglishIMEBridgeOnly: Bool = false,
        fingerprint: String
    ) {
        self.app = app
        self.chineseName = chineseName
        self.proxyBundleName = proxyBundleName
        self.proxyBundleIdentifier = proxyBundleIdentifier
        self.fullPinyin = fullPinyin
        self.initials = initials
        self.alternateNames = alternateNames
        self.userAliases = userAliases
        self.isEnglishIMEBridgeOnly = isEnglishIMEBridgeOnly
        self.fingerprint = fingerprint
    }
}

public struct UserAppOverride: Equatable, Codable, Sendable {
    public var pinyinOverride: String?
    public var customChineseName: String?
    public var extraAliases: [String]
    public var excluded: Bool
    /// Per-app English IME bridge control (`true` = force enable, `false` = force disable, `nil` = follow global `includeEnglishIMEApps`).
    public var enableEnglishIME: Bool?

    public init(
        pinyinOverride: String? = nil,
        customChineseName: String? = nil,
        extraAliases: [String] = [],
        excluded: Bool = false,
        enableEnglishIME: Bool? = nil
    ) {
        self.pinyinOverride = pinyinOverride
        self.customChineseName = customChineseName
        self.extraAliases = extraAliases
        self.excluded = excluded
        self.enableEnglishIME = enableEnglishIME
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.pinyinOverride = try c.decodeIfPresent(String.self, forKey: .pinyinOverride)
        self.customChineseName = try c.decodeIfPresent(String.self, forKey: .customChineseName)
        self.extraAliases = try c.decodeIfPresent([String].self, forKey: .extraAliases) ?? []
        self.excluded = try c.decodeIfPresent(Bool.self, forKey: .excluded) ?? false
        self.enableEnglishIME = try c.decodeIfPresent(Bool.self, forKey: .enableEnglishIME)
    }
}

public struct UserConfig: Equatable, Codable, Sendable {
    public static let currentVersion = 2

    public var version: Int
    public var includeSystemApps: Bool
    public var includeEnglishIMEApps: Bool
    public var namingStyle: ProxyNamingStyle
    public var maxScanDepth: Int
    public var outputDirectory: String?
    public var additionalScanDirectories: [String]
    /// Keyed by CFBundleIdentifier or canonical app name.
    public var appOverrides: [String: UserAppOverride]
    /// Maps lowercase alias (e.g. "ts", "xitong") -> preferred target CFBundleIdentifier or app name.
    public var preferredAliasOwners: [String: String]

    public init(
        version: Int = UserConfig.currentVersion,
        includeSystemApps: Bool = true,
        includeEnglishIMEApps: Bool = false,
        namingStyle: ProxyNamingStyle = .auto,
        maxScanDepth: Int = 2,
        outputDirectory: String? = nil,
        additionalScanDirectories: [String] = [],
        appOverrides: [String: UserAppOverride] = [:],
        preferredAliasOwners: [String: String] = [:]
    ) {
        self.version = version
        self.includeSystemApps = includeSystemApps
        self.includeEnglishIMEApps = includeEnglishIMEApps
        self.namingStyle = namingStyle
        self.maxScanDepth = max(0, min(5, maxScanDepth))
        self.outputDirectory = outputDirectory
        self.additionalScanDirectories = additionalScanDirectories
        self.appOverrides = appOverrides
        self.preferredAliasOwners = preferredAliasOwners
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        self.includeSystemApps = try c.decodeIfPresent(Bool.self, forKey: .includeSystemApps) ?? true
        self.includeEnglishIMEApps = try c.decodeIfPresent(Bool.self, forKey: .includeEnglishIMEApps) ?? false
        self.namingStyle = try c.decodeIfPresent(ProxyNamingStyle.self, forKey: .namingStyle) ?? .auto
        let rawDepth = try c.decodeIfPresent(Int.self, forKey: .maxScanDepth) ?? 2
        self.maxScanDepth = max(0, min(5, rawDepth))
        self.outputDirectory = try c.decodeIfPresent(String.self, forKey: .outputDirectory)
        self.additionalScanDirectories = try c.decodeIfPresent([String].self, forKey: .additionalScanDirectories) ?? []
        self.appOverrides = try c.decodeIfPresent([String: UserAppOverride].self, forKey: .appOverrides) ?? [:]
        self.preferredAliasOwners = try c.decodeIfPresent([String: String].self, forKey: .preferredAliasOwners) ?? [:]
    }
}

public struct ManagedProxyRecord: Equatable, Codable, Sendable {
    public let targetBundleIdentifier: String
    public let targetPath: String
    public let chineseName: String
    public let proxyBundleName: String
    public let proxyBundlePath: String
    public let proxyBundleIdentifier: String
    public let fullPinyin: String
    public let initials: String
    public let alternateNames: [String]
    public let fingerprint: String
    public let updatedAt: Date

    public init(
        targetBundleIdentifier: String,
        targetPath: String,
        chineseName: String,
        proxyBundleName: String,
        proxyBundlePath: String,
        proxyBundleIdentifier: String,
        fullPinyin: String,
        initials: String,
        alternateNames: [String],
        fingerprint: String,
        updatedAt: Date
    ) {
        self.targetBundleIdentifier = targetBundleIdentifier
        self.targetPath = targetPath
        self.chineseName = chineseName
        self.proxyBundleName = proxyBundleName
        self.proxyBundlePath = proxyBundlePath
        self.proxyBundleIdentifier = proxyBundleIdentifier
        self.fullPinyin = fullPinyin
        self.initials = initials
        self.alternateNames = alternateNames
        self.fingerprint = fingerprint
        self.updatedAt = updatedAt
    }
}

public struct SyncManifest: Equatable, Codable, Sendable {
    public static let currentVersion = 2
    public var version: Int
    public var outputDirectory: String
    public var updatedAt: Date
    /// Keyed by targetBundleIdentifier
    public var proxies: [String: ManagedProxyRecord]

    public init(
        version: Int = SyncManifest.currentVersion,
        outputDirectory: String,
        updatedAt: Date = Date(),
        proxies: [String: ManagedProxyRecord] = [:]
    ) {
        self.version = version
        self.outputDirectory = outputDirectory
        self.updatedAt = updatedAt
        self.proxies = proxies
    }
}

public struct OperationFailure: Equatable, Codable, Sendable {
    public let path: String
    public let operation: String
    public let reason: String

    public init(path: String, operation: String, reason: String) {
        self.path = path
        self.operation = operation
        self.reason = reason
    }
}

public enum StringHelpers {
    public static func containsChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
            || (0x3400...0x4DBF).contains(scalar.value)
            || (0x20000...0x2A6DF).contains(scalar.value)
            || (0xF900...0xFAFF).contains(scalar.value)
        }
    }

    public static func isPureASCIIAlphaNumeric(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0)
        }
    }

    public static func sanitizeFilename(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        var cleaned = name.components(separatedBy: forbidden).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix(".") {
            cleaned.removeFirst()
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "AppProxy" : cleaned
    }

    public static func toSimplifiedChinese(_ text: String) -> String {
        guard containsChinese(text) else { return text }
        let mutable = NSMutableString(string: text)
        CFStringTransform(mutable, nil, "Traditional-Simplified" as CFString, false)
        return mutable as String
    }

    public static func fnv1aHex(_ text: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(format: "%016llx", hash)
    }
}
