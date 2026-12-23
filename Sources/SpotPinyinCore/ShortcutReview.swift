import Foundation

public extension AppAliasPlan {
    /// Only show terms that survive preferred-owner and original-name filtering.
    var searchTerms: [String] {
        var seen = Set<String>()
        return ([proxyBundleName] + alternateNames).filter {
            !$0.contains(ChineseIMESegmenter.sixPerEmSpace) && (!$0.contains(" ") || userAliases.contains($0) || $0 == proxyBundleName)
                && seen.insert($0.lowercased()).inserted
        }
    }
}

/// A read-only preview. A changed installation or configuration requires a fresh review.
public struct ShortcutReview: Sendable {
    public let saved: UserConfig
    public let draft: UserConfig
    public let apps: [DiscoveredApp]
    public let plans: [String: AppAliasPlan]
    public let summary: SyncSummary
    public let directory: URL
    public let installed: [String]
    public let collisions: [String: [String]]
    let engine: SyncEngine
    let snapshot: [DiscoveredApp]
    let searchKeys: [String: [String]]
    public let conflictingIDs: Set<String>

    public init(engine: SyncEngine = SyncEngine(), saved: UserConfig, draft: UserConfig) throws {
        try self.init(engine: engine, saved: saved, draft: draft, snapshot: nil)
    }

    init(engine: SyncEngine, saved: UserConfig, draft: UserConfig, snapshot: [DiscoveredApp]?) throws {
        self.engine = engine
        self.saved = saved
        self.draft = draft
        let output = engine.configStore.resolveOutputDirectory(config: draft)
        directory = output
        let discovered = snapshot ?? engine.scanner.scanInstalledApps(includeSystemApps: draft.includeSystemApps,
            maxDepth: draft.maxScanDepth, excludedOutputDirectory: output, extraDirectories: draft.additionalScanDirectories)
        self.snapshot = discovered
        let ordered = engine.buildPlans(apps: discovered, config: draft)
        let byID = Dictionary(uniqueKeysWithValues: ordered.map { ($0.app.bundleIdentifier, $0) })
        plans = byID
        searchKeys = Dictionary(uniqueKeysWithValues: discovered.map { app in
            let plan = byID[app.bundleIdentifier]
            let names = [app.spotlightDisplayName, app.filesystemName, app.effectiveChineseName,
                         app.infoPlistName, app.infoPlistDisplayName, plan?.chineseName].compactMap { $0 }
            return (app.bundleIdentifier, (names + (plan?.searchTerms ?? [])).map(Self.searchKey))
        })
        apps = ordered.map(\.app) + discovered.filter { byID[$0.bundleIdentifier] == nil }
            .sorted { $0.spotlightDisplayName.localizedStandardCompare($1.spotlightDisplayName) == .orderedAscending }
        summary = try engine.applyPlans(ordered, outputDirectory: output, dryRun: true)
        installed = try engine.uninstall(config: draft, dryRun: true).removedPaths
        var owners: [String: [String]] = [:]
        for plan in ordered {
            for term in plan.alternateNames where !term.contains(where: \.isWhitespace) {
                owners[term.lowercased(), default: []].append(plan.app.bundleIdentifier)
            }
        }
        collisions = owners.filter { $0.value.count > 1 }
        conflictingIDs = Set(collisions.values.flatMap { $0 })
    }

    public enum ReviewError: LocalizedError {
        case stale, conflict
        public var errorDescription: String? {
            switch self {
            case .stale: return "应用或配置已变化，请重新扫描并核对更改。"
            case .conflict: return "有快捷方式无法更新，请先处理预览中的冲突。"
            }
        }
    }

    public func apply(removingAll: Bool = false, purgeConfig: Bool = false) throws -> [OperationFailure] {
        let store = engine.configStore
        let failures = try AdvisoryFileLock.withLock(at: store.locksDirectory.appendingPathComponent("config.lock")) {
            guard try store.loadConfig() == saved else { throw ReviewError.stale }
            if removingAll {
                guard try engine.uninstall(config: saved, dryRun: true).removedPaths == installed
                else { throw ReviewError.stale }
                return try engine.uninstall(config: saved, purgeConfig: purgeConfig).failed
            }
            guard !summary.hasFailures else { throw ReviewError.conflict }
            guard try engine.sync(config: draft, dryRun: true) == summary else { throw ReviewError.stale }
            if saved != draft { try store.saveConfig(draft) }
            let ordered = apps.compactMap { plans[$0.bundleIdentifier] }
            return try engine.applyPlans(ordered, outputDirectory: directory).failed
        }
        if removingAll && purgeConfig && failures.isEmpty && !FileManager.default.fileExists(atPath: store.manifestsDirectory.path) {
            _ = unlink(store.locksDirectory.appendingPathComponent("config.lock").path)
            _ = rmdir(store.locksDirectory.path)
            _ = rmdir(store.configDirectory.path)
        }
        return failures
    }
}
