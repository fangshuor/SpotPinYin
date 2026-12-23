import Foundation

public enum AppScope: Int, CaseIterable {
    case selected, all, conflicts
}

public extension ShortcutReview {
    /// Rank exact aliases above prefixes and arbitrary substrings. Never let an
    /// internal identifier like com.example.* drown out a two-letter search.
    func search(_ query: String, scope: AppScope) -> [DiscoveredApp] {
        let key = Self.searchKey(query)
        var buckets = Array(repeating: [DiscoveredApp](), count: 4)
        for app in apps {
            let id = app.bundleIdentifier
            switch scope {
            case .selected where plans[id] == nil: continue
            case .conflicts where !conflictingIDs.contains(id): continue
            default: break
            }
            if key.isEmpty {
                buckets[0].append(app)
                continue
            }
            let tokens = searchKeys[id] ?? []
            if tokens.contains(key) { buckets[0].append(app) }
            else if tokens.contains(where: { $0.hasPrefix(key) }) { buckets[1].append(app) }
            else if tokens.contains(where: { $0.contains(key) }) { buckets[2].append(app) }
            else if key.contains(".") && id.lowercased().contains(key) { buckets[3].append(app) }
        }
        return buckets.flatMap { $0 }
    }

    internal static func searchKey(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { !$0.isWhitespace }
    }

    /// Edits reuse the scan in its original order so naming collisions are
    /// resolved identically. Apply always rescans before any shortcut changes.
    func editing(_ config: UserConfig) throws -> ShortcutReview {
        let sameScope = config.includeSystemApps == draft.includeSystemApps &&
            config.additionalScanDirectories == draft.additionalScanDirectories &&
            config.outputDirectory == draft.outputDirectory &&
            config.maxScanDepth == draft.maxScanDepth
        return try ShortcutReview(engine: engine, saved: saved, draft: config,
                                  snapshot: sameScope ? snapshot : nil)
    }
}

public extension AppAliasPlan {
    var suggestedTerms: [String] {
        let available = searchTerms
        var seen: Set<String> = [chineseName.lowercased()]
        let candidates = [fullPinyin, initials] + userAliases + available
        let terms = candidates.filter { term in
            !term.isEmpty && available.contains(where: { $0.caseInsensitiveCompare(term) == .orderedSame })
                && seen.insert(term.lowercased()).inserted
        }
        return terms.isEmpty ? [proxyBundleName] : terms
    }
}
