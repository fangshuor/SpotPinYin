import Foundation

public struct SyncSummary: Equatable, Sendable {
    public let totalPlanned: Int
    public let created: [AppAliasPlan]
    public let updated: [AppAliasPlan]
    public let unchanged: [AppAliasPlan]
    public let removedPaths: [String]
    public let dryRun: Bool

    public init(
        totalPlanned: Int,
        created: [AppAliasPlan],
        updated: [AppAliasPlan],
        unchanged: [AppAliasPlan],
        removedPaths: [String],
        dryRun: Bool
    ) {
        self.totalPlanned = totalPlanned
        self.created = created
        self.updated = updated
        self.unchanged = unchanged
        self.removedPaths = removedPaths
        self.dryRun = dryRun
    }
}

public struct SyncEngine: Sendable {
    public static let generatorSchemaVersion = "v2-ime-u2006"

    public let scanner: AppScanner
    public let pinyinEngine: PinyinEngine
    public let proxyGenerator: ProxyGenerator
    public let configStore: ConfigStore

    public init(
        scanner: AppScanner = AppScanner(),
        pinyinEngine: PinyinEngine = PinyinEngine(),
        proxyGenerator: ProxyGenerator = ProxyGenerator(),
        configStore: ConfigStore = ConfigStore()
    ) {
        self.scanner = scanner
        self.pinyinEngine = pinyinEngine
        self.proxyGenerator = proxyGenerator
        self.configStore = configStore
    }

    public static func lookupOverride(for app: DiscoveredApp, in config: UserConfig) -> UserAppOverride? {
        if let exact = config.appOverrides[app.bundleIdentifier] {
            return exact
        }
        let candidates = [
            app.bundleIdentifier,
            app.spotlightDisplayName,
            app.filesystemName,
            app.effectiveChineseName,
            app.infoPlistDisplayName,
            app.infoPlistName
        ].compactMap { $0?.lowercased() }

        for (key, value) in config.appOverrides {
            if candidates.contains(key.lowercased()) {
                return value
            }
        }
        return nil
    }

    public func buildPlans(
        apps: [DiscoveredApp],
        config: UserConfig,
        namingStyleOverride: ProxyNamingStyle? = nil,
        includeEnglishIMEOverride: Bool? = nil
    ) -> [AppAliasPlan] {
        let style = namingStyleOverride ?? config.namingStyle
        let includeEnglishIME = includeEnglishIMEOverride ?? config.includeEnglishIMEApps
        var plans: [AppAliasPlan] = []
        var usedBundleNamesLower = Set<String>()

        for app in apps {
            let override = Self.lookupOverride(for: app, in: config)
            if override?.excluded == true {
                continue
            }

            let userAliases = override?.extraAliases ?? []
            let chineseFromUserAlias = userAliases.first(where: { StringHelpers.containsChinese($0) })
            let chineseName = override?.customChineseName
                ?? app.effectiveChineseName
                ?? chineseFromUserAlias

            let isPureEnglishIMEBridge = (chineseName == nil && userAliases.isEmpty && includeEnglishIME && ChineseIMESegmenter.needsEnglishIMEBridge(app.spotlightDisplayName))

            // Build a proxy if the app has a Chinese name/localization, explicit user aliases, or qualifies for English IME bridge
            guard chineseName != nil || !userAliases.isEmpty || isPureEnglishIMEBridge else {
                continue
            }

            let targetLabel = chineseName ?? app.spotlightDisplayName
            let conversion = pinyinEngine.convert(
                targetLabel,
                bundleIdentifier: app.bundleIdentifier,
                pinyinOverride: override?.pinyinOverride
            )

            // Determine desired proxy bundle filename (which Spotlight uses as kMDItemDisplayName)
            let originalIndexedDisplay = app.spotlightDisplayName
            let originalIsChinese = StringHelpers.containsChinese(originalIndexedDisplay)

            let baseCandidateName: String
            if isPureEnglishIMEBridge {
                baseCandidateName = originalIndexedDisplay
            } else {
                switch style {
                case .auto:
                    if originalIsChinese {
                        baseCandidateName = conversion.titleCasePinyin.isEmpty ? app.filesystemName : conversion.titleCasePinyin
                    } else {
                        baseCandidateName = chineseName ?? (conversion.titleCasePinyin.isEmpty ? app.filesystemName : conversion.titleCasePinyin)
                    }
                case .pinyin:
                    baseCandidateName = conversion.titleCasePinyin.isEmpty ? app.filesystemName : conversion.titleCasePinyin
                case .chinese:
                    baseCandidateName = chineseName ?? app.spotlightDisplayName
                }
            }

            var proxyName = StringHelpers.sanitizeFilename(baseCandidateName)
            if usedBundleNamesLower.contains(proxyName.lowercased()) {
                let disambiguator = StringHelpers.sanitizeFilename(app.filesystemName)
                if disambiguator.lowercased() != proxyName.lowercased() {
                    proxyName = "\(proxyName) (\(disambiguator))"
                }
                var counter = 2
                while usedBundleNamesLower.contains(proxyName.lowercased()) {
                    proxyName = "\(StringHelpers.sanitizeFilename(baseCandidateName))-\(counter)"
                    counter += 1
                }
            }
            usedBundleNamesLower.insert(proxyName.lowercased())

            // Assemble search keywords for CFBundleAlternateNames
            var rawKeywords: [String] = []
            if isPureEnglishIMEBridge {
                rawKeywords.append(contentsOf: ChineseIMESegmenter.generateIMEVariants(for: originalIndexedDisplay))
                if app.filesystemName.lowercased() != originalIndexedDisplay.lowercased() {
                    rawKeywords.append(contentsOf: ChineseIMESegmenter.generateIMEVariants(for: app.filesystemName))
                }
            } else {
                if !conversion.fullPinyin.isEmpty {
                    rawKeywords.append(conversion.fullPinyin)
                }
                if !conversion.initials.isEmpty && conversion.initials.count >= 2 {
                    rawKeywords.append(conversion.initials)
                }
                rawKeywords.append(contentsOf: conversion.prefixes)
                if let zhFull = conversion.pureChineseFullPinyin {
                    rawKeywords.append(zhFull)
                }
                if let zhInit = conversion.pureChineseInitials {
                    rawKeywords.append(zhInit)
                }
                rawKeywords.append(contentsOf: conversion.dictionaryAliases)
                rawKeywords.append(contentsOf: userAliases)

                // Chinese IME candidate-box pre-edit variants (both U+0020 and U+2006 Six-Per-Em Space):
                // 1) Known syllables (e.g. "bi li bi li" + "bi li bi li")
                rawKeywords.append(contentsOf: ChineseIMESegmenter.formatKnownSyllables(conversion.syllables))
                // 2) Greedy & ambiguous Pinyin IME splits (e.g. "xi an yu", "fan gan")
                if !conversion.fullPinyin.isEmpty {
                    rawKeywords.append(contentsOf: ChineseIMESegmenter.generateIMEVariants(for: conversion.fullPinyin))
                }
                // 3) Initials typed while Chinese IME is active (e.g. "b l b l", "w x", "h d j s q", "sh z s")
                if conversion.initials.count >= 2 {
                    rawKeywords.append(contentsOf: ChineseIMESegmenter.generateIMEVariants(for: conversion.initials))
                }
                if let zhInit = conversion.pureChineseInitials, zhInit.count >= 2 {
                    rawKeywords.append(contentsOf: ChineseIMESegmenter.generateIMEVariants(for: zhInit))
                }
                // 4) English/ASCII aliases & original English app name typed while Chinese IME is active
                // (e.g. "alipay" -> "a li pa y", "WeChat" -> "w e cha t" / "we cha t", "Safari" -> "sa fa ri")
                // Note: since IME-split strings contain spaces, they never collide with unspaced English searches!
                var asciiCandidates = conversion.dictionaryAliases + userAliases
                if !originalIsChinese {
                    asciiCandidates.append(originalIndexedDisplay)
                }
                for candidate in asciiCandidates where candidate.unicodeScalars.allSatisfy({ $0.isASCII }) {
                    rawKeywords.append(contentsOf: ChineseIMESegmenter.generateIMEVariants(for: candidate))
                }

                // If proxy bundle name is Pinyin (e.g. --naming pinyin on English macOS for WeChat -> Weixin.app),
                // include the Chinese name ("微信") in CFBundleAlternateNames ONLY when the original app isn't already indexed under that Chinese name.
                if let zh = chineseName,
                   zh.lowercased() != originalIndexedDisplay.lowercased(),
                   zh.lowercased() != proxyName.lowercased() {
                    rawKeywords.append(zh)
                }
            }

            // Never duplicate keywords that already match the original app's Spotlight display name or existing alternate names
            let excludedOriginals = Set(
                ([originalIndexedDisplay, app.filesystemName] + app.existingAlternateNames)
                    .map { $0.lowercased() }
            )

            var filteredKeywords: [String] = []
            var seenLower = Set<String>()
            for kw in rawKeywords {
                let trimmed = kw.trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = trimmed.lowercased()
                guard !trimmed.isEmpty,
                      !excludedOriginals.contains(lower),
                      seenLower.insert(lower).inserted else {
                    continue
                }
                filteredKeywords.append(trimmed)
            }

            let sanitizedBID = app.bundleIdentifier.map { ch -> Character in
                if ch.isLetter || ch.isNumber || ch == "." || ch == "-" {
                    return ch
                }
                return "-"
            }
            let proxyBundleID = "\(AppScanner.proxyBundleIDPrefix)\(String(sanitizedBID))"

            let fingerprintInput = [
                Self.generatorSchemaVersion,
                app.bundleIdentifier,
                app.bundleURL.path,
                app.version ?? "",
                proxyName,
                filteredKeywords.joined(separator: "|")
            ].joined(separator: "::")
            let fingerprint = Self.fnv1aHex(fingerprintInput)

            plans.append(
                AppAliasPlan(
                    app: app,
                    chineseName: targetLabel,
                    proxyBundleName: proxyName,
                    proxyBundleIdentifier: proxyBundleID,
                    fullPinyin: conversion.fullPinyin,
                    initials: conversion.initials,
                    alternateNames: filteredKeywords,
                    userAliases: userAliases,
                    fingerprint: fingerprint
                )
            )
        }

        return plans.sorted { $0.chineseName.localizedStandardCompare($1.chineseName) == .orderedAscending }
    }

    public func sync(
        config: UserConfig,
        outputDirectoryOverride: String? = nil,
        includeSystemOverride: Bool? = nil,
        includeEnglishIMEOverride: Bool? = nil,
        namingStyleOverride: ProxyNamingStyle? = nil,
        dryRun: Bool = false,
        force: Bool = false
    ) throws -> SyncSummary {
        let outputDir = configStore.resolveOutputDirectory(config: config, cliOverride: outputDirectoryOverride)
        let includeSystem = includeSystemOverride ?? config.includeSystemApps

        let apps = scanner.scanInstalledApps(
            includeSystemApps: includeSystem,
            excludedOutputDirectory: outputDir,
            extraDirectories: config.additionalScanDirectories
        )
        let plans = buildPlans(
            apps: apps,
            config: config,
            namingStyleOverride: namingStyleOverride,
            includeEnglishIMEOverride: includeEnglishIMEOverride
        )
        return try applyPlans(plans, outputDirectory: outputDir, dryRun: dryRun, force: force)
    }

    public func applyPlans(
        _ plans: [AppAliasPlan],
        outputDirectory: URL,
        dryRun: Bool = false,
        force: Bool = false
    ) throws -> SyncSummary {
        let fm = FileManager.default
        var manifest = configStore.loadManifest(outputDirectory: outputDirectory)

        let plannedByBundleID = Dictionary(uniqueKeysWithValues: plans.map { ($0.app.bundleIdentifier, $0) })
        let plannedBundlePaths = Set(plans.map {
            outputDirectory.appendingPathComponent("\($0.proxyBundleName).app").standardizedFileURL.path
        })

        var removedPaths: [String] = []

        // 1. Identify orphaned proxies from manifest or leftover SpotPinyin bundles in outputDirectory
        for (targetBID, record) in manifest.proxies {
            let stillPlanned = plannedByBundleID[targetBID] != nil
            let pathChanged = plannedByBundleID[targetBID].map {
                outputDirectory.appendingPathComponent("\($0.proxyBundleName).app").standardizedFileURL.path != URL(fileURLWithPath: record.proxyBundlePath).standardizedFileURL.path
            } ?? false

            if !stillPlanned || pathChanged {
                let oldURL = URL(fileURLWithPath: record.proxyBundlePath)
                if fm.fileExists(atPath: oldURL.path) && ProxyGenerator.isSpotPinyinManagedBundle(at: oldURL) {
                    if !dryRun {
                        try? fm.removeItem(at: oldURL)
                    }
                    removedPaths.append(oldURL.path)
                }
                if !stillPlanned {
                    manifest.proxies.removeValue(forKey: targetBID)
                }
            }
        }

        if let existingItems = try? fm.contentsOfDirectory(at: outputDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for item in existingItems where item.pathExtension.lowercased() == "app" {
                let stdPath = item.standardizedFileURL.path
                if !plannedBundlePaths.contains(stdPath),
                   !removedPaths.contains(stdPath),
                   ProxyGenerator.isSpotPinyinManagedBundle(at: item) {
                    if !dryRun {
                        try? fm.removeItem(at: item)
                    }
                    removedPaths.append(stdPath)
                }
            }
        }

        // 2. Create or incrementally update planned proxies
        var created: [AppAliasPlan] = []
        var updated: [AppAliasPlan] = []
        var unchanged: [AppAliasPlan] = []

        let launcherURL: URL? = dryRun ? nil : try proxyGenerator.locateLauncherExecutable()

        for plan in plans {
            let bundleURL = outputDirectory.appendingPathComponent("\(plan.proxyBundleName).app", isDirectory: true)
            let existingRecord = manifest.proxies[plan.app.bundleIdentifier]
            let existsOnDisk = fm.fileExists(atPath: bundleURL.path)

            if !force,
               existsOnDisk,
               let record = existingRecord,
               record.fingerprint == plan.fingerprint,
               URL(fileURLWithPath: record.proxyBundlePath).standardizedFileURL.path == bundleURL.standardizedFileURL.path {
                unchanged.append(plan)
                continue
            }

            let isNew = !existsOnDisk && existingRecord == nil
            if !dryRun {
                _ = try proxyGenerator.generateProxyBundle(
                    plan: plan,
                    in: outputDirectory,
                    launcherURL: launcherURL
                )
                manifest.proxies[plan.app.bundleIdentifier] = ManagedProxyRecord(
                    targetBundleIdentifier: plan.app.bundleIdentifier,
                    targetPath: plan.app.bundleURL.path,
                    chineseName: plan.chineseName,
                    proxyBundleName: plan.proxyBundleName,
                    proxyBundlePath: bundleURL.path,
                    proxyBundleIdentifier: plan.proxyBundleIdentifier,
                    fullPinyin: plan.fullPinyin,
                    initials: plan.initials,
                    alternateNames: plan.alternateNames,
                    fingerprint: plan.fingerprint,
                    updatedAt: Date()
                )
            }

            if isNew {
                created.append(plan)
            } else {
                updated.append(plan)
            }
        }

        if !dryRun {
            manifest.outputDirectory = outputDirectory.path
            manifest.updatedAt = Date()
            try configStore.saveManifest(manifest)
            if !created.isEmpty || !updated.isEmpty {
                ProxyGenerator.triggerSpotlightImport(directory: outputDirectory)
            }
        }

        return SyncSummary(
            totalPlanned: plans.count,
            created: created,
            updated: updated,
            unchanged: unchanged,
            removedPaths: removedPaths.sorted(),
            dryRun: dryRun
        )
    }

    /// Removes only orphaned proxy bundles whose target applications no longer exist on disk.
    public func cleanOrphans(config: UserConfig, outputDirectoryOverride: String? = nil, dryRun: Bool = false) throws -> [String] {
        let fm = FileManager.default
        let outputDir = configStore.resolveOutputDirectory(config: config, cliOverride: outputDirectoryOverride)
        var manifest = configStore.loadManifest(outputDirectory: outputDir)
        var removed: [String] = []

        for (targetBID, record) in manifest.proxies {
            let targetExists = fm.fileExists(atPath: record.targetPath)
            let proxyURL = URL(fileURLWithPath: record.proxyBundlePath)
            if !targetExists {
                if fm.fileExists(atPath: proxyURL.path) && ProxyGenerator.isSpotPinyinManagedBundle(at: proxyURL) {
                    if !dryRun {
                        try? fm.removeItem(at: proxyURL)
                    }
                    removed.append(proxyURL.path)
                }
                if !dryRun {
                    manifest.proxies.removeValue(forKey: targetBID)
                }
            } else if !fm.fileExists(atPath: proxyURL.path) && !dryRun {
                manifest.proxies.removeValue(forKey: targetBID)
            }
        }

        // Also scan outputDir for untracked SpotPinyin proxies with missing targets
        if let items = try? fm.contentsOfDirectory(at: outputDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for item in items where item.pathExtension.lowercased() == "app" {
                guard ProxyGenerator.isSpotPinyinManagedBundle(at: item),
                      !removed.contains(item.path) else { continue }
                let infoURL = item.appendingPathComponent("Contents/Info.plist")
                if let data = try? Data(contentsOf: infoURL),
                   let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                   let targetPath = plist["SpotPinyinTargetPath"] as? String,
                   !fm.fileExists(atPath: targetPath) {
                    if !dryRun {
                        try? fm.removeItem(at: item)
                    }
                    removed.append(item.path)
                }
            }
        }

        if !dryRun {
            manifest.updatedAt = Date()
            try configStore.saveManifest(manifest)
        }

        return removed.sorted()
    }

    /// Completely removes all SpotPinyin-generated proxy bundles and optionally purges configuration.
    public func uninstall(
        config: UserConfig,
        outputDirectoryOverride: String? = nil,
        purgeConfig: Bool = false
    ) throws -> [String] {
        let fm = FileManager.default
        let outputDir = configStore.resolveOutputDirectory(config: config, cliOverride: outputDirectoryOverride)
        let manifest = configStore.loadManifest(outputDirectory: outputDir)
        var removed: [String] = []

        for (_, record) in manifest.proxies {
            let url = URL(fileURLWithPath: record.proxyBundlePath)
            if fm.fileExists(atPath: url.path) && ProxyGenerator.isSpotPinyinManagedBundle(at: url) {
                try? fm.removeItem(at: url)
                removed.append(url.path)
            }
        }

        if let items = try? fm.contentsOfDirectory(at: outputDir, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension.lowercased() == "app" {
                if !removed.contains(item.path) && ProxyGenerator.isSpotPinyinManagedBundle(at: item) {
                    try? fm.removeItem(at: item)
                    removed.append(item.path)
                }
            }
        }

        // Remove outputDir if now empty (ignoring .DS_Store)
        if let remaining = try? fm.contentsOfDirectory(atPath: outputDir.path) {
            let nonTrivial = remaining.filter { $0 != ".DS_Store" }
            if nonTrivial.isEmpty {
                try? fm.removeItem(at: outputDir)
            }
        }

        if purgeConfig {
            try? fm.removeItem(at: configStore.configDirectory)
        } else if fm.fileExists(atPath: configStore.manifestFileURL.path) {
            try? fm.removeItem(at: configStore.manifestFileURL)
        }

        return removed.sorted()
    }

    private static func fnv1aHex(_ text: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(format: "%016llx", hash)
    }
}
