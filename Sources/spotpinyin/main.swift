import Foundation
import SpotPinyinCore

enum SpotPinyinCLI {
    static let version = "0.1.0"

    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let subcommand = args.first else {
            printHelp()
            return
        }

        let rest = Array(args.dropFirst())
        do {
            switch subcommand {
            case "scan":
                try runScan(rest)
            case "sync":
                try runSync(rest)
            case "add":
                try runAdd(rest)
            case "remove", "rm":
                try runRemove(rest)
            case "exclude":
                try runSetExcluded(rest, excluded: true)
            case "include":
                try runSetExcluded(rest, excluded: false)
            case "list", "ls":
                try runList(rest)
            case "doctor":
                try runDoctor(rest)
            case "clean":
                try runClean(rest)
            case "uninstall":
                try runUninstall(rest)
            case "pinyin":
                runPinyin(rest)
            case "version", "--version", "-v":
                print("spotpinyin \(version)")
            case "help", "--help", "-h":
                printHelp()
            default:
                fputs("Unknown command: '\(subcommand)'. Run `spotpinyin --help` for usage.\n", stderr)
                exit(1)
            }
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    // MARK: - Subcommands

    private static func runScan(_ args: [String]) throws {
        let flags = ParsedFlags(args)
        let store = ConfigStore()
        let config = try store.loadConfig()
        let includeSystem = flags.boolOverride(trueFlag: "--system", falseFlag: "--no-system") ?? config.includeSystemApps
        let includeEnglishIME = flags.boolOverride(trueFlag: "--english-ime", falseFlag: "--no-english-ime") ?? config.includeEnglishIMEApps
        let naming = try flags.namingStyle() ?? config.namingStyle
        let outputDir = store.resolveOutputDirectory(config: config, cliOverride: flags.value(for: "--output-dir"))

        let engine = SyncEngine(configStore: store)
        let apps = engine.scanner.scanInstalledApps(
            includeSystemApps: includeSystem,
            excludedOutputDirectory: outputDir,
            extraDirectories: config.additionalScanDirectories
        )
        let plans = engine.buildPlans(
            apps: apps,
            config: config,
            namingStyleOverride: naming,
            includeEnglishIMEOverride: includeEnglishIME
        )

        if flags.has("--json") {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(plans)
            print(String(data: data, encoding: .utf8) ?? "[]")
            return
        }

        if plans.isEmpty {
            print("No Chinese or localized applications found to index.")
            return
        }

        let headers = ["Original App", "Chinese Name", "Proxy App", "Full Pinyin", "Initials", "Extra Aliases"]
        let rows: [[String]] = plans.map { plan in
            let extras = plan.alternateNames.filter {
                $0 != plan.fullPinyin && $0 != plan.initials && !$0.contains(" ") && !$0.contains(ChineseIMESegmenter.sixPerEmSpace)
            }
            return [
                plan.app.spotlightDisplayName,
                plan.chineseName,
                "\(plan.proxyBundleName).app",
                plan.fullPinyin,
                plan.initials,
                extras.prefix(5).joined(separator: ", ")
            ]
        }
        TablePrinter.printTable(headers: headers, rows: rows)
        print("\nTotal: \(plans.count) application(s) ready for Spotlight Pinyin search (system apps: \(includeSystem ? "included" : "excluded")).")
    }

    private static func runSync(_ args: [String]) throws {
        let flags = ParsedFlags(args)
        let store = ConfigStore()
        let config = try store.loadConfig()
        let includeSystem = flags.boolOverride(trueFlag: "--system", falseFlag: "--no-system")
        let includeEnglishIME = flags.boolOverride(trueFlag: "--english-ime", falseFlag: "--no-english-ime")
        let naming = try flags.namingStyle()
        let outputOverride = flags.value(for: "--output-dir")
        let dryRun = flags.has("--dry-run")
        let force = flags.has("--force")

        let outputDir = store.resolveOutputDirectory(config: config, cliOverride: outputOverride)
        let engine = SyncEngine(configStore: store)
        let summary = try engine.sync(
            config: config,
            outputDirectoryOverride: outputOverride,
            includeSystemOverride: includeSystem,
            includeEnglishIMEOverride: includeEnglishIME,
            namingStyleOverride: naming,
            dryRun: dryRun,
            force: force
        )

        let prefix = dryRun ? "[DRY-RUN] " : ""
        print("\(prefix)SpotPinyin sync complete -> \(outputDir.path)")
        print("  Planned:   \(summary.totalPlanned)")
        print("  Created:   \(summary.created.count)")
        print("  Updated:   \(summary.updated.count)")
        print("  Unchanged: \(summary.unchanged.count)")
        print("  Removed:   \(summary.removedPaths.count)")

        for plan in summary.created {
            print("  + \(plan.proxyBundleName).app -> \(plan.app.bundleURL.path) [\(plan.alternateNames.prefix(5).joined(separator: ", "))]")
        }
        for plan in summary.updated {
            print("  ~ \(plan.proxyBundleName).app -> \(plan.app.bundleURL.path)")
        }
        for removed in summary.removedPaths {
            print("  - \(removed)")
        }
    }

    private static func runAdd(_ args: [String]) throws {
        let flags = ParsedFlags(args)
        guard flags.positionals.count >= 2 else {
            fputs("Usage: spotpinyin add <app-name-or-bundle-id> <alias1> [alias2 ...] [--no-sync]\n", stderr)
            exit(1)
        }

        let targetQuery = flags.positionals[0]
        let newAliases = Array(flags.positionals.dropFirst())
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let store = ConfigStore()
        var config = try store.loadConfig()
        let key = resolveOverrideKey(query: targetQuery, config: config, store: store)

        var entry = config.appOverrides[key] ?? UserAppOverride()
        entry.excluded = false
        for alias in newAliases {
            if !entry.extraAliases.contains(where: { $0.caseInsensitiveCompare(alias) == .orderedSame }) {
                entry.extraAliases.append(alias)
            }
        }
        config.appOverrides[key] = entry
        try store.saveConfig(config)

        print("Added alias(es) [\(newAliases.joined(separator: ", "))] for '\(key)'.")
        if !flags.has("--no-sync") {
            let summary = try SyncEngine(configStore: store).sync(config: config)
            print("Synced \(summary.totalPlanned) proxy app(s) (\(summary.created.count) created, \(summary.updated.count) updated).")
        }
    }

    private static func runRemove(_ args: [String]) throws {
        let flags = ParsedFlags(args)
        guard let targetQuery = flags.positionals.first else {
            fputs("Usage: spotpinyin remove <app-name-or-bundle-id> [alias1 ...] [--no-sync]\n", stderr)
            exit(1)
        }

        let aliasesToRemove = Array(flags.positionals.dropFirst())
        let store = ConfigStore()
        var config = try store.loadConfig()
        let key = resolveOverrideKey(query: targetQuery, config: config, store: store)

        guard var entry = config.appOverrides[key] else {
            print("No custom override found for '\(key)'.")
            return
        }

        if aliasesToRemove.isEmpty {
            config.appOverrides.removeValue(forKey: key)
            print("Removed all custom overrides for '\(key)'.")
        } else {
            let lowerSet = Set(aliasesToRemove.map { $0.lowercased() })
            entry.extraAliases.removeAll { lowerSet.contains($0.lowercased()) }
            config.appOverrides[key] = entry
            print("Removed alias(es) [\(aliasesToRemove.joined(separator: ", "))] from '\(key)'.")
        }

        try store.saveConfig(config)
        if !flags.has("--no-sync") {
            let summary = try SyncEngine(configStore: store).sync(config: config)
            print("Synced \(summary.totalPlanned) proxy app(s).")
        }
    }

    private static func runSetExcluded(_ args: [String], excluded: Bool) throws {
        let flags = ParsedFlags(args)
        guard let targetQuery = flags.positionals.first else {
            let verb = excluded ? "exclude" : "include"
            fputs("Usage: spotpinyin \(verb) <app-name-or-bundle-id> [--no-sync]\n", stderr)
            exit(1)
        }

        let store = ConfigStore()
        var config = try store.loadConfig()
        let key = resolveOverrideKey(query: targetQuery, config: config, store: store)

        var entry = config.appOverrides[key] ?? UserAppOverride()
        entry.excluded = excluded
        config.appOverrides[key] = entry
        try store.saveConfig(config)

        print("\(excluded ? "Excluded" : "Re-included") '\(key)'.")
        if !flags.has("--no-sync") {
            let summary = try SyncEngine(configStore: store).sync(config: config)
            print("Synced \(summary.totalPlanned) proxy app(s) (\(summary.removedPaths.count) removed).")
        }
    }

    private static func runList(_ args: [String]) throws {
        let flags = ParsedFlags(args)
        let store = ConfigStore()
        let config = try store.loadConfig()
        let outputDir = store.resolveOutputDirectory(config: config, cliOverride: flags.value(for: "--output-dir"))
        let manifest = store.loadManifest(outputDirectory: outputDir)

        let records = manifest.proxies.values.sorted {
            $0.chineseName.localizedStandardCompare($1.chineseName) == .orderedAscending
        }

        if flags.has("--json") {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(records)
            print(String(data: data, encoding: .utf8) ?? "[]")
            return
        }

        if records.isEmpty {
            print("No synced proxy applications yet. Run `spotpinyin sync` to generate them.")
            return
        }

        let headers = ["Proxy App", "Chinese Name", "Keywords", "Target Path"]
        let rows = records.map { r in
            [
                "\(r.proxyBundleName).app",
                r.chineseName,
                r.alternateNames.prefix(6).joined(separator: ", "),
                r.targetPath
            ]
        }
        TablePrinter.printTable(headers: headers, rows: rows)
        print("\nManaged directory: \(manifest.outputDirectory) (\(records.count) proxy app(s))")
    }

    private static func runDoctor(_ args: [String]) throws {
        let flags = ParsedFlags(args)
        let store = ConfigStore()
        let config = try store.loadConfig()
        let verifyQuery = flags.value(for: "--verify")
        let outputOverride = flags.value(for: "--output-dir")

        let report = DoctorService(configStore: store).runDiagnostics(
            config: config,
            outputDirectoryOverride: outputOverride,
            verifyQuery: verifyQuery
        )

        print("SpotPinyin Doctor Report")
        print(String(repeating: "-", count: 64))
        for item in report.checks {
            let badge: String
            switch item.status {
            case .pass: badge = "[PASS]"
            case .warn: badge = "[WARN]"
            case .fail: badge = "[FAIL]"
            }
            print("\(badge) \(item.name): \(item.detail)")
        }

        if !report.aliasCollisions.isEmpty {
            print("\nShared Short Aliases (Spotlight will list all matching apps):")
            for (alias, apps) in report.aliasCollisions.sorted(by: { $0.key < $1.key }) {
                print("  '\(alias)' -> \(apps.sorted().joined(separator: ", "))")
            }
        }

        if report.hasFailures {
            exit(1)
        }
    }

    private static func runClean(_ args: [String]) throws {
        let flags = ParsedFlags(args)
        let store = ConfigStore()
        let config = try store.loadConfig()
        let dryRun = flags.has("--dry-run")
        let removed = try SyncEngine(configStore: store).cleanOrphans(
            config: config,
            outputDirectoryOverride: flags.value(for: "--output-dir"),
            dryRun: dryRun
        )

        if removed.isEmpty {
            print("No orphaned proxy applications found.")
        } else {
            let prefix = dryRun ? "[DRY-RUN] Would remove" : "Removed"
            print("\(prefix) \(removed.count) orphaned proxy application(s):")
            for path in removed {
                print("  - \(path)")
            }
        }
    }

    private static func runUninstall(_ args: [String]) throws {
        let flags = ParsedFlags(args)
        let store = ConfigStore()
        let config = try store.loadConfig()
        let purge = flags.has("--purge")
        let removed = try SyncEngine(configStore: store).uninstall(
            config: config,
            outputDirectoryOverride: flags.value(for: "--output-dir"),
            purgeConfig: purge
        )

        print("Uninstalled \(removed.count) SpotPinyin proxy application(s).")
        for path in removed {
            print("  - \(path)")
        }
        if purge {
            print("Purged configuration directory \(store.configDirectory.path).")
        } else {
            print("Original applications were never modified. User config preserved at \(store.configFileURL.path) (use `--purge` to remove).")
        }
    }

    private static func runPinyin(_ args: [String]) {
        guard !args.isEmpty else {
            fputs("Usage: spotpinyin pinyin <text>\n", stderr)
            exit(1)
        }
        let text = args.joined(separator: " ")
        let res = PinyinEngine().convert(text)
        print("Input:        \(res.sourceText)")
        print("Syllables:    \(res.syllables.joined(separator: " "))")
        print("Full Pinyin:  \(res.fullPinyin)")
        print("Initials:     \(res.initials)")
        print("Prefixes:     \(res.prefixes.isEmpty ? "-" : res.prefixes.joined(separator: ", "))")
        if let zhFull = res.pureChineseFullPinyin {
            print("Chinese Only: \(zhFull) (\(res.pureChineseInitials ?? "-"))")
        }
        let imePreview = ChineseIMESegmenter.generateIMEVariants(for: res.fullPinyin.isEmpty ? text : res.fullPinyin)
            .filter { !$0.contains(ChineseIMESegmenter.sixPerEmSpace) }
        print("IME Splits:   \(imePreview.isEmpty ? "-" : imePreview.joined(separator: " | ")) (+ U+2006 Six-Per-Em Space)")
        print("Dict Aliases: \(res.dictionaryAliases.isEmpty ? "-" : res.dictionaryAliases.joined(separator: ", "))")
    }

    // MARK: - Helpers

    private static func resolveOverrideKey(query: String, config: UserConfig, store: ConfigStore) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existingKey = config.appOverrides.keys.first(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existingKey
        }
        let outDir = store.resolveOutputDirectory(config: config)
        let apps = AppScanner().scanInstalledApps(
            includeSystemApps: true,
            excludedOutputDirectory: outDir,
            extraDirectories: config.additionalScanDirectories
        )
        let lower = trimmed.lowercased().replacingOccurrences(of: ".app", with: "")
        if let matched = apps.first(where: { app in
            [
                app.bundleIdentifier,
                app.spotlightDisplayName,
                app.filesystemName,
                app.effectiveChineseName,
                app.infoPlistDisplayName,
                app.infoPlistName
            ]
            .compactMap { $0?.lowercased() }
            .contains(lower)
        }) {
            return matched.bundleIdentifier
        }
        return trimmed
    }

    private static func printHelp() {
        print("""
        spotpinyin \(version) — Native Pinyin, initials & custom aliases for macOS Spotlight.
        No background daemon. No replacement launcher. No modifications to original apps.

        USAGE:
          spotpinyin <command> [options]

        COMMANDS:
          scan                     Preview discovered Chinese & localized apps and generated Pinyin
          sync                     Create or incrementally update Spotlight Pinyin proxy apps
          add <app> <alias...>     Add custom search aliases to an application (and sync)
          remove <app> [alias...]  Remove custom aliases from an application
          exclude <app>            Exclude an application from SpotPinyin sync
          include <app>            Re-include a previously excluded application
          list                     List currently active SpotPinyin proxy bundles
          doctor                   Check Spotlight indexing, signatures, orphans & live queries
          clean                    Remove orphaned proxy apps whose original apps were uninstalled
          uninstall                Remove all SpotPinyin proxy apps and restore original state
          pinyin <text>            Test Pinyin, polyphone & initials conversion on any string
          version                  Print version information

        OPTIONS:
          --system / --no-system         Include or exclude /System/Applications localized Chinese names
          --english-ime / --no-english-ime  Also create Chinese-IME pre-edit bridges for pure-English apps
          --naming <style>               Proxy naming style: auto (default, zero-duplicate), pinyin, chinese
          --output-dir <dir>       Custom proxy bundle directory (default: ~/Applications/SpotPinyin)
          --dry-run                Preview changes without writing or deleting files
          --force                  Rebuild all proxy bundles even if unchanged
          --verify <query>         (doctor) Verify a live Spotlight mdfind application query
          --purge                  (uninstall) Also delete ~/.config/spotpinyin
          --json                   (scan, list) Output machine-readable JSON
        """)
    }
}

private struct ParsedFlags {
    private let rawArgs: [String]
    let flags: Set<String>
    let values: [String: String]
    let positionals: [String]

    init(_ args: [String]) {
        self.rawArgs = args
        let valueOptions: Set<String> = ["--output-dir", "--naming", "--verify"]
        var parsedFlags = Set<String>()
        var parsedValues: [String: String] = [:]
        var parsedPositionals: [String] = []

        var i = 0
        while i < args.count {
            let arg = args[i]
            if arg.hasPrefix("--") {
                if let eqIdx = arg.firstIndex(of: "=") {
                    let key = String(arg[..<eqIdx])
                    let val = String(arg[arg.index(after: eqIdx)...])
                    parsedValues[key] = val
                } else if valueOptions.contains(arg), i + 1 < args.count {
                    parsedValues[arg] = args[i + 1]
                    i += 1
                } else {
                    parsedFlags.insert(arg)
                }
            } else {
                parsedPositionals.append(arg)
            }
            i += 1
        }

        self.flags = parsedFlags
        self.values = parsedValues
        self.positionals = parsedPositionals
    }

    func has(_ flag: String) -> Bool {
        flags.contains(flag)
    }

    func value(for key: String) -> String? {
        values[key]
    }

    func boolOverride(trueFlag: String, falseFlag: String) -> Bool? {
        if flags.contains(falseFlag) { return false }
        if flags.contains(trueFlag) { return true }
        return nil
    }

    func namingStyle() throws -> ProxyNamingStyle? {
        guard let raw = values["--naming"] else { return nil }
        guard let style = ProxyNamingStyle(rawValue: raw.lowercased()) else {
            throw NSError(
                domain: "SpotPinyinCLI",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Invalid --naming '\(raw)'. Expected: auto, pinyin, or chinese."]
            )
        }
        return style
    }
}

private enum TablePrinter {
    static func displayWidth(_ text: String) -> Int {
        var width = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x1100...0x115F).contains(v)
                || (0x2E80...0xA4CF).contains(v)
                || (0xAC00...0xD7A3).contains(v)
                || (0xF900...0xFAFF).contains(v)
                || (0xFE10...0xFE6F).contains(v)
                || (0xFF00...0xFF60).contains(v)
                || (0xFFE0...0xFFE6).contains(v)
                || (0x20000...0x2FFFD).contains(v) {
                width += 2
            } else {
                width += 1
            }
        }
        return width
    }

    static func pad(_ text: String, toWidth target: Int) -> String {
        let diff = max(0, target - displayWidth(text))
        return text + String(repeating: " ", count: diff)
    }

    static func printTable(headers: [String], rows: [[String]]) {
        var widths = headers.map { displayWidth($0) }
        for row in rows {
            for (idx, col) in row.enumerated() where idx < widths.count {
                widths[idx] = min(44, max(widths[idx], displayWidth(col)))
            }
        }

        let headerLine = headers.enumerated().map { idx, col in
            pad(col, toWidth: widths[idx])
        }.joined(separator: "  ")
        print(headerLine)
        print(String(repeating: "-", count: displayWidth(headerLine)))

        for row in rows {
            let line = row.enumerated().map { idx, col in
                let truncated = truncate(col, maxWidth: widths[idx])
                return idx == row.count - 1 ? truncated : pad(truncated, toWidth: widths[idx])
            }.joined(separator: "  ")
            print(line)
        }
    }

    private static func truncate(_ text: String, maxWidth: Int) -> String {
        guard displayWidth(text) > maxWidth else { return text }
        var out = ""
        var current = 0
        for ch in text {
            let w = displayWidth(String(ch))
            if current + w + 1 > maxWidth {
                return out + "…"
            }
            out.append(ch)
            current += w
        }
        return out
    }
}

SpotPinyinCLI.main()
