import Foundation

public struct SyncSummary: Equatable, Sendable {
    public let totalPlanned: Int
    public let created: [AppAliasPlan]
    public let updated: [AppAliasPlan]
    public let unchanged: [AppAliasPlan]
    public let removedPaths: [String]
    public let failed: [OperationFailure]
    public let duplicateDisplayNames: [String]
    public let dryRun: Bool

    public var hasFailures: Bool { !failed.isEmpty }

    public init(
        totalPlanned: Int,
        created: [AppAliasPlan],
        updated: [AppAliasPlan],
        unchanged: [AppAliasPlan],
        removedPaths: [String],
        failed: [OperationFailure] = [],
        duplicateDisplayNames: [String] = [],
        dryRun: Bool
    ) {
        self.totalPlanned = totalPlanned
        self.created = created
        self.updated = updated
        self.unchanged = unchanged
        self.removedPaths = removedPaths
        self.failed = failed
        self.duplicateDisplayNames = duplicateDisplayNames
        self.dryRun = dryRun
    }
}

public struct CleanSummary: Equatable, Sendable {
    public let removedPaths: [String]
    public let failed: [OperationFailure]
    public let dryRun: Bool

    public var hasFailures: Bool { !failed.isEmpty }

    public init(removedPaths: [String], failed: [OperationFailure] = [], dryRun: Bool) {
        self.removedPaths = removedPaths
        self.failed = failed
        self.dryRun = dryRun
    }
}

public struct UninstallSummary: Equatable, Sendable {
    public let removedPaths: [String]
    public let removedOutputDirectory: Bool
    public let purgedConfigDirectory: String?
    public let failed: [OperationFailure]
    public let dryRun: Bool

    public var hasFailures: Bool { !failed.isEmpty }

    public init(
        removedPaths: [String],
        removedOutputDirectory: Bool = false,
        purgedConfigDirectory: String? = nil,
        failed: [OperationFailure] = [],
        dryRun: Bool
    ) {
        self.removedPaths = removedPaths
        self.removedOutputDirectory = removedOutputDirectory
        self.purgedConfigDirectory = purgedConfigDirectory
        self.failed = failed
        self.dryRun = dryRun
    }
}

public struct SyncEngine: Sendable {
    public static let generatorSchemaVersion = "v3-safe-ime"

    public let scanner: AppScanner
    public let pinyinEngine: PinyinEngine
    public let proxyGenerator: ProxyGenerator
    public let configStore: ConfigStore
    public let lockTimeoutSeconds: TimeInterval

    public init(
        scanner: AppScanner = AppScanner(),
        pinyinEngine: PinyinEngine = PinyinEngine(),
        proxyGenerator: ProxyGenerator = ProxyGenerator(),
        configStore: ConfigStore = ConfigStore(),
        lockTimeoutSeconds: TimeInterval = 2.0
    ) {
        self.scanner = scanner
        self.pinyinEngine = pinyinEngine
        self.proxyGenerator = proxyGenerator
        self.configStore = configStore
        self.lockTimeoutSeconds = lockTimeoutSeconds
    }

    public static func lookupOverride(for app: DiscoveredApp, in config: UserConfig) -> UserAppOverride? {
        if let exact = config.appOverrides[app.bundleIdentifier] {
            return exact
        }
        let candidates = appMatchingTokens(for: app)
        for (key, value) in config.appOverrides {
            if candidates.contains(key.lowercased()) {
                return value
            }
        }
        return nil
    }

    public static func appMatchesIdentifierOrName(_ app: DiscoveredApp, query: String) -> Bool {
        let normalized = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: ".app", with: "")
        guard !normalized.isEmpty else { return false }
        return appMatchingTokens(for: app).contains(normalized)
    }

    private static func appMatchingTokens(for app: DiscoveredApp) -> Set<String> {
        let raw: [String?] = [
            app.bundleIdentifier,
            app.spotlightDisplayName,
            app.filesystemName,
            app.effectiveChineseName,
            app.effectiveChineseName.map(StringHelpers.toSimplifiedChinese),
            app.infoPlistDisplayName,
            app.infoPlistName
        ]
        return Set(raw.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
    }

    public func buildPlans(
        apps: [DiscoveredApp],
        config: UserConfig,
        namingStyleOverride: ProxyNamingStyle? = nil,
        includeEnglishIMEOverride: Bool? = nil
    ) -> [AppAliasPlan] {
        let style = namingStyleOverride ?? config.namingStyle
        let globalEnglishIME = includeEnglishIMEOverride ?? config.includeEnglishIMEApps
        var plans: [AppAliasPlan] = []
        var usedBundleNamesLower = Set<String>()

        // Resolve preferred alias owners ("ts" -> target app bundleIdentifier)
        var resolvedPreferredBundleIDByAlias: [String: String] = [:]
        for (rawAlias, ownerQuery) in config.preferredAliasOwners {
            let aliasLower = rawAlias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !aliasLower.isEmpty else { continue }
            if let matchedApp = apps.first(where: { Self.appMatchesIdentifierOrName($0, query: ownerQuery) }) {
                resolvedPreferredBundleIDByAlias[aliasLower] = matchedApp.bundleIdentifier
            } else {
                resolvedPreferredBundleIDByAlias[aliasLower] = ownerQuery
            }
        }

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

            let effectiveEnglishIME = override?.enableEnglishIME ?? globalEnglishIME
            let isPureEnglishIMEBridge = (
                chineseName == nil
                && userAliases.isEmpty
                && effectiveEnglishIME
                && ChineseIMESegmenter.needsEnglishIMEBridge(app.spotlightDisplayName)
            )

            guard chineseName != nil || !userAliases.isEmpty || isPureEnglishIMEBridge else {
                continue
            }

            let targetLabel = chineseName ?? app.spotlightDisplayName
            let conversion = pinyinEngine.convert(
                targetLabel,
                bundleIdentifier: app.bundleIdentifier,
                pinyinOverride: override?.pinyinOverride
            )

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
                rawKeywords.append(contentsOf: conversion.hybridAliases)
                rawKeywords.append(contentsOf: conversion.dictionaryAliases)
                rawKeywords.append(contentsOf: userAliases)

                // Chinese IME candidate-box pre-edit variants (U+0020 + U+2006 Six-Per-Em Space)
                rawKeywords.append(contentsOf: ChineseIMESegmenter.formatKnownSyllables(conversion.syllables))
                if !conversion.fullPinyin.isEmpty {
                    rawKeywords.append(contentsOf: ChineseIMESegmenter.generateIMEVariants(for: conversion.fullPinyin))
                }
                if conversion.initials.count >= 2 {
                    rawKeywords.append(contentsOf: ChineseIMESegmenter.generateIMEVariants(for: conversion.initials))
                }
                if let zhInit = conversion.pureChineseInitials, zhInit.count >= 2 {
                    rawKeywords.append(contentsOf: ChineseIMESegmenter.generateIMEVariants(for: zhInit))
                }

                var asciiCandidates = conversion.dictionaryAliases + conversion.hybridAliases + userAliases
                if !originalIsChinese {
                    asciiCandidates.append(originalIndexedDisplay)
                }
                for candidate in asciiCandidates where candidate.unicodeScalars.allSatisfy({ $0.isASCII }) {
                    rawKeywords.append(contentsOf: ChineseIMESegmenter.generateIMEVariants(for: candidate))
                }

                if let zh = chineseName {
                    let simplified = StringHelpers.toSimplifiedChinese(zh)
                    for candidateZh in [zh, simplified] {
                        if candidateZh.lowercased() != originalIndexedDisplay.lowercased(),
                           candidateZh.lowercased() != proxyName.lowercased() {
                            rawKeywords.append(candidateZh)
                        }
                    }
                }
            }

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
                      !excludedOriginals.contains(lower) else {
                    continue
                }
                // Respect `spotpinyin prefer <alias> <owner>` reservation:
                // Never strip an app's own full Pinyin unless user explicitly preferred another app for that exact alias.
                if let preferredOwnerBID = resolvedPreferredBundleIDByAlias[lower],
                   preferredOwnerBID.caseInsensitiveCompare(app.bundleIdentifier) != .orderedSame {
                    continue
                }
                if seenLower.insert(lower).inserted {
                    filteredKeywords.append(trimmed)
                }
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
            let fingerprint = StringHelpers.fnv1aHex(fingerprintInput)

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
                    isEnglishIMEBridgeOnly: isPureEnglishIMEBridge,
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
        try ConfigStore.validateSafeOutputDirectory(outputDir)

        let includeSystem = includeSystemOverride ?? config.includeSystemApps
        let apps = scanner.scanInstalledApps(
            includeSystemApps: includeSystem,
            maxDepth: config.maxScanDepth,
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
        try ConfigStore.validateSafeOutputDirectory(outputDirectory)
        let lockURL = configStore.lockFileURL(for: outputDirectory)

        return try AdvisoryFileLock.withLock(at: lockURL, timeoutSeconds: lockTimeoutSeconds) {
            try applyPlansLocked(plans, outputDirectory: outputDirectory, dryRun: dryRun, force: force)
        }
    }

    private func applyPlansLocked(
        _ plans: [AppAliasPlan],
        outputDirectory: URL,
        dryRun: Bool,
        force: Bool
    ) throws -> SyncSummary {
        let fm = FileManager.default
        let canonicalOutDir = ConfigStore.canonicalDirectoryPath(outputDirectory)

        // 1. Pre-flight: load isolated manifest (throws on corruption before any disk mutation!)
        var manifest = try configStore.loadManifest(outputDirectory: outputDirectory)

        // Detect plans sharing exact display name with original app (e.g. English IME bridges or --naming chinese)
        let duplicateDisplayNames = plans
            .filter { $0.proxyBundleName.caseInsensitiveCompare($0.app.spotlightDisplayName) == .orderedSame }
            .map { $0.proxyBundleName }

        // 2. Determine which plans actually require build/update vs unchanged vs conflict
        var created: [AppAliasPlan] = []
        var updated: [AppAliasPlan] = []
        var unchanged: [AppAliasPlan] = []
        var failed: [OperationFailure] = []
        var pendingBuilds: [(plan: AppAliasPlan, bundleURL: URL, isNew: Bool, allowRebind: Bool)] = []

        let plannedByBundleID = Dictionary(uniqueKeysWithValues: plans.map { ($0.app.bundleIdentifier, $0) })

        for plan in plans {
            let bundleURL = outputDirectory.appendingPathComponent("\(plan.proxyBundleName).app", isDirectory: true).standardizedFileURL
            let existingRecord = manifest.proxies[plan.app.bundleIdentifier]
            let existsOnDisk = ProxyGenerator.itemExistsOrIsSymlink(at: bundleURL)

            // Safety Check: Never overwrite symlinks or unmanaged user applications (even with --force!)
            if existsOnDisk {
                if ProxyGenerator.isSymbolicLink(at: bundleURL) {
                    failed.append(OperationFailure(
                        path: bundleURL.path,
                        operation: "sync",
                        reason: "Refusing to overwrite symbolic link."
                    ))
                    continue
                }
                let inspection = ProxyGenerator.inspectBundle(at: bundleURL)
                if !inspection.isManaged {
                    failed.append(OperationFailure(
                        path: bundleURL.path,
                        operation: "sync",
                        reason: "Refusing to overwrite non-SpotPinyin application."
                    ))
                    continue
                }
                // Check if existing managed proxy belonged to another target that is NO LONGER planned
                if let existingTarget = inspection.targetBundleIdentifier,
                   existingTarget != plan.app.bundleIdentifier {
                    if let otherPlan = plannedByBundleID[existingTarget],
                       otherPlan.proxyBundleName.caseInsensitiveCompare(plan.proxyBundleName) == .orderedSame {
                        failed.append(OperationFailure(
                            path: bundleURL.path,
                            operation: "sync",
                            reason: "Proxy name collision between \(existingTarget) and \(plan.app.bundleIdentifier)."
                        ))
                        continue
                    }
                }
            }

            if !force,
               existsOnDisk,
               let record = existingRecord,
               record.fingerprint == plan.fingerprint,
               URL(fileURLWithPath: record.proxyBundlePath).standardizedFileURL.path == bundleURL.path {
                unchanged.append(plan)
                continue
            }

            let isNew = !existsOnDisk && existingRecord == nil
            let allowRebind = existsOnDisk && (ProxyGenerator.inspectBundle(at: bundleURL).targetBundleIdentifier != plan.app.bundleIdentifier)
            pendingBuilds.append((plan, bundleURL, isNew, allowRebind))
        }

        // 3. Pre-flight Launcher check BEFORE modifying or deleting ANY existing proxy!
        let launcherURL: URL?
        if !dryRun && !pendingBuilds.isEmpty {
            launcherURL = try proxyGenerator.locateLauncherExecutable()
        } else {
            launcherURL = nil
        }

        // 4. Generate & atomically replace new/updated proxies FIRST
        var renamedOldPathsToClean: [(targetBID: String, oldURL: URL)] = []

        for item in pendingBuilds {
            let plan = item.plan
            let bundleURL = item.bundleURL

            if dryRun {
                if item.isNew {
                    created.append(plan)
                } else {
                    updated.append(plan)
                }
                continue
            }

            let previousRecord = manifest.proxies[plan.app.bundleIdentifier]
            do {
                _ = try proxyGenerator.generateProxyBundle(
                    plan: plan,
                    in: outputDirectory,
                    launcherURL: launcherURL,
                    allowManagedTargetRebind: item.allowRebind
                )

                if let prev = previousRecord {
                    let oldURL = URL(fileURLWithPath: prev.proxyBundlePath).standardizedFileURL
                    if oldURL.path != bundleURL.path {
                        renamedOldPathsToClean.append((plan.app.bundleIdentifier, oldURL))
                    }
                }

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

                if item.isNew {
                    created.append(plan)
                } else {
                    updated.append(plan)
                }
            } catch {
                // Existing proxy (if any) was preserved untouched due to staging + atomic replace!
                failed.append(OperationFailure(
                    path: bundleURL.path,
                    operation: "generate",
                    reason: error.localizedDescription
                ))
            }
        }

        // 5. Persist manifest checkpoint after successful builds, BEFORE cleaning obsolete proxies
        if !dryRun && (!created.isEmpty || !updated.isEmpty) {
            manifest.outputDirectory = outputDirectory.standardizedFileURL.path
            manifest.updatedAt = Date()
            try configStore.saveManifest(manifest, for: outputDirectory)
        }

        // 6. Clean expired/obsolete SpotPinyin-managed proxies LAST
        let activePlannedBundlePathsLower = Set(plans.map {
            outputDirectory.appendingPathComponent("\($0.proxyBundleName).app", isDirectory: true).standardizedFileURL.path.lowercased()
        })

        var removedPaths: [String] = []
        var candidateRemovals: [(manifestKey: String?, url: URL)] = []

        // 6a. Proxies in manifest whose target is no longer planned
        for (targetBID, record) in manifest.proxies {
            if plannedByBundleID[targetBID] == nil {
                candidateRemovals.append((targetBID, URL(fileURLWithPath: record.proxyBundlePath).standardizedFileURL))
            } else if dryRun, let newPlan = plannedByBundleID[targetBID] {
                let newURL = outputDirectory.appendingPathComponent("\(newPlan.proxyBundleName).app", isDirectory: true).standardizedFileURL
                let oldURL = URL(fileURLWithPath: record.proxyBundlePath).standardizedFileURL
                if newURL.path.lowercased() != oldURL.path.lowercased() {
                    candidateRemovals.append((nil, oldURL))
                }
            }
        }

        // 6b. Old paths left behind by renamed proxies that succeeded in Step 4
        for renamed in renamedOldPathsToClean {
            if !activePlannedBundlePathsLower.contains(renamed.oldURL.path.lowercased()) {
                candidateRemovals.append((nil, renamed.oldURL))
            }
        }

        // 6c. Untracked SpotPinyin-managed bundles in outputDirectory that aren't in active plans
        if let existingItems = try? fm.contentsOfDirectory(at: outputDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for item in existingItems where item.pathExtension.lowercased() == "app" {
                let stdURL = item.standardizedFileURL
                if !activePlannedBundlePathsLower.contains(stdURL.path.lowercased()),
                   !candidateRemovals.contains(where: { $0.url.path.lowercased() == stdURL.path.lowercased() }),
                   ProxyGenerator.isSpotPinyinManagedBundle(at: stdURL) {
                    candidateRemovals.append((nil, stdURL))
                }
            }
        }

        for candidate in candidateRemovals {
            let url = candidate.url
            let parentCanonical = ConfigStore.canonicalDirectoryPath(url.deletingLastPathComponent())

            // Never delete anything outside `outputDirectory`
            guard parentCanonical == canonicalOutDir else {
                continue
            }

            guard ProxyGenerator.itemExistsOrIsSymlink(at: url) else {
                if !dryRun, let key = candidate.manifestKey {
                    manifest.proxies.removeValue(forKey: key)
                }
                continue
            }

            // Never delete symlinks or unmanaged user applications
            guard !ProxyGenerator.isSymbolicLink(at: url),
                  ProxyGenerator.isSpotPinyinManagedBundle(at: url) else {
                continue
            }

            if dryRun {
                removedPaths.append(url.path)
            } else {
                do {
                    try fm.removeItem(at: url)
                    removedPaths.append(url.path)
                    if let key = candidate.manifestKey {
                        manifest.proxies.removeValue(forKey: key)
                    }
                } catch {
                    failed.append(OperationFailure(
                        path: url.path,
                        operation: "remove",
                        reason: error.localizedDescription
                    ))
                }
            }
        }

        // 7. Save final manifest state and trigger Spotlight import
        if !dryRun {
            manifest.outputDirectory = outputDirectory.standardizedFileURL.path
            manifest.updatedAt = Date()
            try configStore.saveManifest(manifest, for: outputDirectory)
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
            failed: failed,
            duplicateDisplayNames: duplicateDisplayNames.sorted(),
            dryRun: dryRun
        )
    }

    /// Removes only orphaned proxy bundles whose target applications no longer exist on disk.
    public func cleanOrphans(
        config: UserConfig,
        outputDirectoryOverride: String? = nil,
        dryRun: Bool = false
    ) throws -> CleanSummary {
        let outputDir = configStore.resolveOutputDirectory(config: config, cliOverride: outputDirectoryOverride)
        try ConfigStore.validateSafeOutputDirectory(outputDir)
        let lockURL = configStore.lockFileURL(for: outputDir)

        return try AdvisoryFileLock.withLock(at: lockURL, timeoutSeconds: lockTimeoutSeconds) {
            let fm = FileManager.default
            let canonicalOutDir = ConfigStore.canonicalDirectoryPath(outputDir)
            var manifest = try configStore.loadManifest(outputDirectory: outputDir)
            var removed: [String] = []
            var failed: [OperationFailure] = []

            for (targetBID, record) in manifest.proxies {
                let targetExists = fm.fileExists(atPath: record.targetPath)
                let proxyURL = URL(fileURLWithPath: record.proxyBundlePath).standardizedFileURL
                let parentCanonical = ConfigStore.canonicalDirectoryPath(proxyURL.deletingLastPathComponent())

                if !targetExists {
                    guard parentCanonical == canonicalOutDir else { continue }
                    if ProxyGenerator.itemExistsOrIsSymlink(at: proxyURL) {
                        guard !ProxyGenerator.isSymbolicLink(at: proxyURL),
                              ProxyGenerator.isSpotPinyinManagedBundle(at: proxyURL) else {
                            continue
                        }
                        if dryRun {
                            removed.append(proxyURL.path)
                        } else {
                            do {
                                try fm.removeItem(at: proxyURL)
                                removed.append(proxyURL.path)
                                manifest.proxies.removeValue(forKey: targetBID)
                            } catch {
                                failed.append(OperationFailure(
                                    path: proxyURL.path,
                                    operation: "remove",
                                    reason: error.localizedDescription
                                ))
                            }
                        }
                    } else if !dryRun {
                        manifest.proxies.removeValue(forKey: targetBID)
                    }
                } else if !ProxyGenerator.itemExistsOrIsSymlink(at: proxyURL) && !dryRun {
                    manifest.proxies.removeValue(forKey: targetBID)
                }
            }

            // Also inspect untracked SpotPinyin-managed bundles in outputDir with missing targets
            if let items = try? fm.contentsOfDirectory(at: outputDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for item in items where item.pathExtension.lowercased() == "app" {
                    let stdURL = item.standardizedFileURL
                    guard !removed.contains(stdURL.path),
                          !ProxyGenerator.isSymbolicLink(at: stdURL) else { continue }
                    let inspection = ProxyGenerator.inspectBundle(at: stdURL)
                    guard inspection.isManaged,
                          let targetPath = inspection.targetPath,
                          !fm.fileExists(atPath: targetPath) else {
                        continue
                    }
                    if dryRun {
                        removed.append(stdURL.path)
                    } else {
                        do {
                            try fm.removeItem(at: stdURL)
                            removed.append(stdURL.path)
                        } catch {
                            failed.append(OperationFailure(
                                path: stdURL.path,
                                operation: "remove",
                                reason: error.localizedDescription
                            ))
                        }
                    }
                }
            }

            if !dryRun {
                manifest.updatedAt = Date()
                try configStore.saveManifest(manifest, for: outputDir)
            }

            return CleanSummary(removedPaths: removed.sorted(), failed: failed, dryRun: dryRun)
        }
    }

    /// Removes all SpotPinyin-generated proxy bundles in the resolved output directory, with full `--dry-run` support.
    public func uninstall(
        config: UserConfig,
        outputDirectoryOverride: String? = nil,
        purgeConfig: Bool = false,
        dryRun: Bool = false
    ) throws -> UninstallSummary {
        let outputDir = configStore.resolveOutputDirectory(config: config, cliOverride: outputDirectoryOverride)
        try ConfigStore.validateSafeOutputDirectory(outputDir)
        let lockURL = configStore.lockFileURL(for: outputDir)

        return try AdvisoryFileLock.withLock(at: lockURL, timeoutSeconds: lockTimeoutSeconds) {
            let fm = FileManager.default
            let canonicalOutDir = ConfigStore.canonicalDirectoryPath(outputDir)
            let manifest = try configStore.loadManifest(outputDirectory: outputDir)

            var candidates: [URL] = []
            for (_, record) in manifest.proxies {
                let url = URL(fileURLWithPath: record.proxyBundlePath).standardizedFileURL
                if ConfigStore.canonicalDirectoryPath(url.deletingLastPathComponent()) == canonicalOutDir {
                    candidates.append(url)
                }
            }

            if let items = try? fm.contentsOfDirectory(at: outputDir, includingPropertiesForKeys: nil) {
                for item in items where item.pathExtension.lowercased() == "app" {
                    let stdURL = item.standardizedFileURL
                    if !candidates.contains(where: { $0.path.lowercased() == stdURL.path.lowercased() }) {
                        candidates.append(stdURL)
                    }
                }
            }

            var removed: [String] = []
            var failed: [OperationFailure] = []

            for url in candidates {
                guard ProxyGenerator.itemExistsOrIsSymlink(at: url) else { continue }
                guard !ProxyGenerator.isSymbolicLink(at: url),
                      ProxyGenerator.isSpotPinyinManagedBundle(at: url) else {
                    continue
                }
                if dryRun {
                    removed.append(url.path)
                } else {
                    do {
                        try fm.removeItem(at: url)
                        removed.append(url.path)
                    } catch {
                        failed.append(OperationFailure(
                            path: url.path,
                            operation: "uninstall",
                            reason: error.localizedDescription
                        ))
                    }
                }
            }

            var removedOutDir = false
            if !dryRun, failed.isEmpty, let remaining = try? fm.contentsOfDirectory(atPath: outputDir.path) {
                let nonTrivial = remaining.filter { $0 != ".DS_Store" }
                if nonTrivial.isEmpty {
                    do {
                        try fm.removeItem(at: outputDir)
                        removedOutDir = true
                    } catch {
                        // Non-fatal if directory itself couldn't be removed
                    }
                }
            }

            var purgedConfigPath: String? = nil
            if purgeConfig {
                purgedConfigPath = configStore.configDirectory.path
                if !dryRun && failed.isEmpty && fm.fileExists(atPath: configStore.configDirectory.path) {
                    do {
                        try fm.removeItem(at: configStore.configDirectory)
                    } catch {
                        failed.append(OperationFailure(
                            path: configStore.configDirectory.path,
                            operation: "purge-config",
                            reason: error.localizedDescription
                        ))
                    }
                }
            } else if !dryRun && failed.isEmpty {
                do {
                    try configStore.deleteManifest(for: outputDir)
                } catch {
                    failed.append(OperationFailure(
                        path: configStore.manifestFileURL(for: outputDir).path,
                        operation: "delete-manifest",
                        reason: error.localizedDescription
                    ))
                }
            }

            return UninstallSummary(
                removedPaths: removed.sorted(),
                removedOutputDirectory: removedOutDir,
                purgedConfigDirectory: purgedConfigPath,
                failed: failed,
                dryRun: dryRun
            )
        }
    }
}
