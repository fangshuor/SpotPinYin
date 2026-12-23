import Foundation

public struct CLIExecutionResult: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Testable command runner implementing all CLI subcommands, strict `--dry-run` safety, and formatted reporting.
public struct CommandExecutor: Sendable {
    public static let version = "0.2.0"

    public let configStore: ConfigStore
    public let syncEngine: SyncEngine
    public let doctorService: DoctorService

    public init(
        configStore: ConfigStore = ConfigStore(),
        proxyGenerator: ProxyGenerator = ProxyGenerator(),
        scanner: AppScanner = AppScanner()
    ) {
        self.configStore = configStore
        self.syncEngine = SyncEngine(
            scanner: scanner,
            pinyinEngine: PinyinEngine(),
            proxyGenerator: proxyGenerator,
            configStore: configStore
        )
        self.doctorService = DoctorService(
            configStore: configStore,
            proxyGenerator: proxyGenerator
        )
    }

    public func execute(_ arguments: [String]) -> CLIExecutionResult {
        var outLines: [String] = []
        var errLines: [String] = []

        func emit(_ line: String = "") { outLines.append(line) }
        func emitErr(_ line: String) { errLines.append(line) }

        let command: ParsedCommand
        do {
            command = try CLIParser.parse(arguments)
        } catch {
            emitErr("Error: \(error.localizedDescription)")
            return CLIExecutionResult(exitCode: 2, stdout: "", stderr: errLines.joined(separator: "\n"))
        }

        do {
            // Serialise configuration read-modify-write and its associated sync.
            let configLock = AdvisoryFileLock(lockFileURL: configStore.locksDirectory.appendingPathComponent("config.lock"))
            switch command {
            case .sync(_, _, _, _, false, _), .add(_, _, false, _), .remove(_, _, false, _),
                 .setExcluded(_, _, false, _), .imeSet(_, _, false, _), .preferSet(_, _, false, _),
                 .preferClear(_, false, _), .configSet(_, _, false), .configReset(false),
                 .clean(_, false), .uninstall(_, _, false):
                try configLock.acquire()
            default: break
            }
            var code: Int32 = 0
            defer {
                configLock.release()
                if case .uninstall(_, true, false) = command,
                   code == 0,
                   !FileManager.default.fileExists(atPath: configStore.manifestsDirectory.path) {
                    _ = unlink(configStore.locksDirectory.appendingPathComponent("config.lock").path)
                    _ = rmdir(configStore.locksDirectory.path)
                    _ = rmdir(configStore.configDirectory.path)
                }
            }
            switch command {
            case .help:
                emit(Self.helpText())

            case .version:
                emit("spotpinyin \(Self.version)")

            case .scan(let includeSystem, let includeEnglishIME, let naming, let outputDir, let json):
                try handleScan(includeSystem: includeSystem, includeEnglishIME: includeEnglishIME, naming: naming, outputOverride: outputDir, json: json, emit: emit)

            case .sync(let includeSystem, let includeEnglishIME, let naming, let outputDir, let dryRun, let force):
                code = try handleSync(includeSystem: includeSystem, includeEnglishIME: includeEnglishIME, naming: naming, outputOverride: outputDir, dryRun: dryRun, force: force, emit: emit, emitErr: emitErr)

            case .add(let target, let aliases, let dryRun, let noSync):
                code = try handleAdd(target: target, aliases: aliases, dryRun: dryRun, noSync: noSync, emit: emit, emitErr: emitErr)

            case .remove(let target, let aliases, let dryRun, let noSync):
                code = try handleRemove(target: target, aliases: aliases, dryRun: dryRun, noSync: noSync, emit: emit, emitErr: emitErr)

            case .setExcluded(let target, let excluded, let dryRun, let noSync):
                code = try handleSetExcluded(target: target, excluded: excluded, dryRun: dryRun, noSync: noSync, emit: emit, emitErr: emitErr)

            case .imeList(let json):
                try handleIMEList(json: json, emit: emit)

            case .imeSet(let enabled, let targets, let dryRun, let noSync):
                code = try handleIMESet(enabled: enabled, targets: targets, dryRun: dryRun, noSync: noSync, emit: emit, emitErr: emitErr)

            case .preferList(let json):
                try handlePreferList(json: json, emit: emit)

            case .preferSet(let alias, let target, let dryRun, let noSync):
                code = try handlePreferSet(alias: alias, target: target, dryRun: dryRun, noSync: noSync, emit: emit, emitErr: emitErr)

            case .preferClear(let alias, let dryRun, let noSync):
                code = try handlePreferClear(alias: alias, dryRun: dryRun, noSync: noSync, emit: emit, emitErr: emitErr)

            case .configShow(let json):
                try handleConfigShow(json: json, emit: emit)

            case .configSet(let key, let value, let dryRun):
                try handleConfigSet(key: key, value: value, dryRun: dryRun, emit: emit)

            case .configReset(let dryRun):
                try handleConfigReset(dryRun: dryRun, emit: emit)

            case .list(let outputDir, let json):
                try handleList(outputOverride: outputDir, json: json, emit: emit)

            case .doctor(let outputDir, let verifyQuery, let verifyAll):
                code = try handleDoctor(outputOverride: outputDir, verifyQuery: verifyQuery, verifyAll: verifyAll, emit: emit)

            case .clean(let outputDir, let dryRun):
                code = try handleClean(outputOverride: outputDir, dryRun: dryRun, emit: emit, emitErr: emitErr)

            case .uninstall(let outputDir, let purge, let dryRun):
                code = try handleUninstall(outputOverride: outputDir, purge: purge, dryRun: dryRun, emit: emit, emitErr: emitErr)

            case .pinyin(let text):
                handlePinyin(text: text, emit: emit)
            }

            return CLIExecutionResult(
                exitCode: code,
                stdout: outLines.joined(separator: "\n"),
                stderr: errLines.joined(separator: "\n")
            )
        } catch {
            emitErr("Error: \(error.localizedDescription)")
            return CLIExecutionResult(
                exitCode: 1,
                stdout: outLines.joined(separator: "\n"),
                stderr: errLines.joined(separator: "\n")
            )
        }
    }

    // MARK: - Handlers

    private func handleScan(
        includeSystem: Bool?,
        includeEnglishIME: Bool?,
        naming: ProxyNamingStyle?,
        outputOverride: String?,
        json: Bool,
        emit: (String) -> Void
    ) throws {
        let config = try configStore.loadConfig()
        let sys = includeSystem ?? config.includeSystemApps
        let ime = includeEnglishIME ?? config.includeEnglishIMEApps
        let style = naming ?? config.namingStyle
        let outputDir = configStore.resolveOutputDirectory(config: config, cliOverride: outputOverride)

        let apps = syncEngine.scanner.scanInstalledApps(
            includeSystemApps: sys,
            maxDepth: config.maxScanDepth,
            excludedOutputDirectory: outputDir,
            extraDirectories: config.additionalScanDirectories
        )
        let plans = syncEngine.buildPlans(apps: apps, config: config, namingStyleOverride: style, includeEnglishIMEOverride: ime)

        if json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(plans)
            emit(String(data: data, encoding: .utf8) ?? "[]")
            return
        }

        if plans.isEmpty {
            emit("No Chinese or localized applications found to index.")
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
                plan.searchTerms.contains(where: { $0.caseInsensitiveCompare(plan.initials) == .orderedSame }) ? plan.initials : "—",
                extras.prefix(5).joined(separator: ", ")
            ]
        }
        for line in CLITableFormatter.formatTable(headers: headers, rows: rows) {
            emit(line)
        }
        emit("")
        emit("Total: \(plans.count) application(s) ready for Spotlight Pinyin search (system apps: \(sys ? "included" : "excluded"), global english-ime: \(ime ? "on" : "off")).")
    }

    private func handleSync(
        includeSystem: Bool?,
        includeEnglishIME: Bool?,
        naming: ProxyNamingStyle?,
        outputOverride: String?,
        dryRun: Bool,
        force: Bool,
        emit: (String) -> Void,
        emitErr: (String) -> Void
    ) throws -> Int32 {
        let config = try configStore.loadConfig()
        let outputDir = configStore.resolveOutputDirectory(config: config, cliOverride: outputOverride)

        // Warn when transient CLI flags differ from persisted config
        var transientNotices: [String] = []
        if let sys = includeSystem, sys != config.includeSystemApps {
            transientNotices.append("Note: `--\(sys ? "system" : "no-system")` is a one-time override (saved config `system-apps` is \(config.includeSystemApps)). Persist via `spotpinyin config set system-apps \(sys)`.")
        }
        if let ime = includeEnglishIME, ime != config.includeEnglishIMEApps {
            transientNotices.append("Note: `--\(ime ? "english-ime" : "no-english-ime")` is a one-time override (saved config `english-ime` is \(config.includeEnglishIMEApps)). Persist via `spotpinyin config set english-ime \(ime)`.")
        }
        for note in transientNotices {
            emit(note)
        }

        let summary = try syncEngine.sync(
            config: config,
            outputDirectoryOverride: outputOverride,
            includeSystemOverride: includeSystem,
            includeEnglishIMEOverride: includeEnglishIME,
            namingStyleOverride: naming,
            dryRun: dryRun,
            force: force
        )

        printSyncSummary(summary, outputDir: outputDir, emit: emit, emitErr: emitErr)
        return summary.hasFailures ? 1 : 0
    }

    private func handleAdd(
        target: String,
        aliases: [String],
        dryRun: Bool,
        noSync: Bool,
        emit: (String) -> Void,
        emitErr: (String) -> Void
    ) throws -> Int32 {
        var config = try configStore.loadConfig()
        let key = try resolveOverrideKey(query: target, config: config, emit: emit)

        var entry = config.appOverrides[key] ?? UserAppOverride()
        entry.excluded = false
        for alias in aliases {
            if !entry.extraAliases.contains(where: { $0.caseInsensitiveCompare(alias) == .orderedSame }) {
                entry.extraAliases.append(alias)
            }
        }
        config.appOverrides[key] = entry

        let prefix = dryRun ? "[DRY-RUN] " : ""
        if !dryRun {
            try configStore.saveConfig(config)
        }
        emit("\(prefix)Added alias(es) [\(aliases.joined(separator: ", "))] for '\(key)'.")

        if !noSync {
            let outDir = configStore.resolveOutputDirectory(config: config)
            let summary = try syncEngine.sync(config: config, dryRun: dryRun)
            printSyncSummary(summary, outputDir: outDir, emit: emit, emitErr: emitErr)
            return summary.hasFailures ? 1 : 0
        }
        return 0
    }

    private func handleRemove(
        target: String,
        aliases: [String],
        dryRun: Bool,
        noSync: Bool,
        emit: (String) -> Void,
        emitErr: (String) -> Void
    ) throws -> Int32 {
        var config = try configStore.loadConfig()
        let key = try resolveOverrideKey(query: target, config: config, emit: emit)

        guard var entry = config.appOverrides[key] else {
            emit("No custom override found for '\(key)'.")
            return 0
        }

        let prefix = dryRun ? "[DRY-RUN] " : ""
        let requested = Set(aliases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        let removed = entry.extraAliases.filter { aliases.isEmpty || requested.contains($0.lowercased()) }
        guard !removed.isEmpty else {
            emit("No matching custom aliases for '\(key)'. Built-in aliases and preferred owners are unchanged.")
            return 0
        }
        entry.extraAliases.removeAll { removed.contains($0) }
        config.appOverrides[key] = entry == UserAppOverride() ? nil : entry
        emit("\(prefix)Removed alias(es) [\(removed.joined(separator: ", "))] from '\(key)'.")

        if !dryRun {
            try configStore.saveConfig(config)
        }

        if !noSync {
            let outDir = configStore.resolveOutputDirectory(config: config)
            let summary = try syncEngine.sync(config: config, dryRun: dryRun)
            printSyncSummary(summary, outputDir: outDir, emit: emit, emitErr: emitErr)
            return summary.hasFailures ? 1 : 0
        }
        return 0
    }

    private func handleSetExcluded(
        target: String,
        excluded: Bool,
        dryRun: Bool,
        noSync: Bool,
        emit: (String) -> Void,
        emitErr: (String) -> Void
    ) throws -> Int32 {
        var config = try configStore.loadConfig()
        let key = try resolveOverrideKey(query: target, config: config, emit: emit)

        var entry = config.appOverrides[key] ?? UserAppOverride()
        entry.excluded = excluded
        config.appOverrides[key] = entry

        let prefix = dryRun ? "[DRY-RUN] " : ""
        if !dryRun {
            try configStore.saveConfig(config)
        }
        emit("\(prefix)\(excluded ? "Excluded" : "Re-included") '\(key)'.")

        if !noSync {
            let outDir = configStore.resolveOutputDirectory(config: config)
            let summary = try syncEngine.sync(config: config, dryRun: dryRun)
            printSyncSummary(summary, outputDir: outDir, emit: emit, emitErr: emitErr)
            return summary.hasFailures ? 1 : 0
        }
        return 0
    }

    private func handleIMEList(json: Bool, emit: (String) -> Void) throws {
        let config = try configStore.loadConfig()
        let perApp = config.appOverrides
            .compactMap { key, val -> (String, Bool)? in
                guard let enabled = val.enableEnglishIME else { return nil }
                return (key, enabled)
            }
            .sorted { $0.0 < $1.0 }

        if json {
            let dict = Dictionary(uniqueKeysWithValues: perApp)
            let data = try JSONSerialization.data(withJSONObject: [
                "globalEnglishIME": config.includeEnglishIMEApps,
                "apps": dict
            ], options: [.prettyPrinted, .sortedKeys])
            emit(String(data: data, encoding: .utf8) ?? "{}")
            return
        }

        emit("Global English IME Bridge: \(config.includeEnglishIMEApps ? "enabled" : "disabled")")
        if perApp.isEmpty {
            emit("Per-app English IME rules: none (use `spotpinyin ime enable <App>` to enable for specific English apps).")
        } else {
            for (appKey, enabled) in perApp {
                emit("  \(enabled ? "[ENABLED] " : "[DISABLED]") \(appKey)")
            }
        }
    }

    private func handleIMESet(
        enabled: Bool,
        targets: [String],
        dryRun: Bool,
        noSync: Bool,
        emit: (String) -> Void,
        emitErr: (String) -> Void
    ) throws -> Int32 {
        var config = try configStore.loadConfig()
        var resolvedKeys: [String] = []
        for target in targets {
            let key = try resolveOverrideKey(query: target, config: config, emit: emit)
            var entry = config.appOverrides[key] ?? UserAppOverride()
            if enabled {
                entry.excluded = false
            }
            entry.enableEnglishIME = enabled
            config.appOverrides[key] = entry
            resolvedKeys.append(key)
        }

        let prefix = dryRun ? "[DRY-RUN] " : ""
        if !dryRun {
            try configStore.saveConfig(config)
        }
        emit("\(prefix)\(enabled ? "Enabled" : "Disabled") Chinese-IME bridge for: \(resolvedKeys.joined(separator: ", ")).")

        if !noSync {
            let outDir = configStore.resolveOutputDirectory(config: config)
            let summary = try syncEngine.sync(config: config, dryRun: dryRun)
            printSyncSummary(summary, outputDir: outDir, emit: emit, emitErr: emitErr)
            return summary.hasFailures ? 1 : 0
        }
        return 0
    }

    private func handlePreferList(json: Bool, emit: (String) -> Void) throws {
        let config = try configStore.loadConfig()
        if json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config.preferredAliasOwners)
            emit(String(data: data, encoding: .utf8) ?? "{}")
            return
        }
        if config.preferredAliasOwners.isEmpty {
            emit("No preferred alias owners configured. Use `spotpinyin prefer <alias> <app>` to resolve shared short aliases.")
            return
        }
        emit("Preferred Alias Owners:")
        for (alias, owner) in config.preferredAliasOwners.sorted(by: { $0.key < $1.key }) {
            emit("  '\(alias)' -> \(owner)")
        }
    }

    private func handlePreferSet(
        alias: String,
        target: String,
        dryRun: Bool,
        noSync: Bool,
        emit: (String) -> Void,
        emitErr: (String) -> Void
    ) throws -> Int32 {
        let cleanAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanAlias.isEmpty else {
            throw CLIParseError.missingArguments(usage: "spotpinyin prefer <alias> <app>")
        }
        var config = try configStore.loadConfig()
        let ownerKey = try resolveOverrideKey(query: target, config: config, emit: emit)
        config.preferredAliasOwners[cleanAlias] = ownerKey

        let prefix = dryRun ? "[DRY-RUN] " : ""
        if !dryRun {
            try configStore.saveConfig(config)
        }
        emit("\(prefix)Assigned alias '\(cleanAlias)' exclusively to '\(ownerKey)' among SpotPinyin-managed proxies.")

        if !noSync {
            let outDir = configStore.resolveOutputDirectory(config: config)
            let summary = try syncEngine.sync(config: config, dryRun: dryRun)
            printSyncSummary(summary, outputDir: outDir, emit: emit, emitErr: emitErr)
            return summary.hasFailures ? 1 : 0
        }
        return 0
    }

    private func handlePreferClear(
        alias: String,
        dryRun: Bool,
        noSync: Bool,
        emit: (String) -> Void,
        emitErr: (String) -> Void
    ) throws -> Int32 {
        let cleanAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var config = try configStore.loadConfig()
        let removed = config.preferredAliasOwners.removeValue(forKey: cleanAlias)

        let prefix = dryRun ? "[DRY-RUN] " : ""
        if removed == nil {
            emit("No preferred owner was configured for alias '\(cleanAlias)'.")
            return 0
        }
        if !dryRun {
            try configStore.saveConfig(config)
        }
        emit("\(prefix)Cleared preferred owner for alias '\(cleanAlias)'.")

        if !noSync {
            let outDir = configStore.resolveOutputDirectory(config: config)
            let summary = try syncEngine.sync(config: config, dryRun: dryRun)
            printSyncSummary(summary, outputDir: outDir, emit: emit, emitErr: emitErr)
            return summary.hasFailures ? 1 : 0
        }
        return 0
    }

    private func handleConfigShow(json: Bool, emit: (String) -> Void) throws {
        let config = try configStore.loadConfig()
        if json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(config)
            emit(String(data: data, encoding: .utf8) ?? "{}")
            return
        }
        let resolvedOut = configStore.resolveOutputDirectory(config: config).path
        emit("SpotPinyin Configuration (\(configStore.configFileURL.path))")
        emit("  system-apps:   \(config.includeSystemApps)")
        emit("  english-ime:   \(config.includeEnglishIMEApps)")
        emit("  naming:        \(config.namingStyle.rawValue)")
        emit("  scan-depth:    \(config.maxScanDepth)")
        emit("  output-dir:    \(resolvedOut)\(config.outputDirectory == nil ? " (default)" : "")")
        emit("  app-overrides: \(config.appOverrides.count)")
        emit("  prefer-rules:  \(config.preferredAliasOwners.count)")
    }

    private func handleConfigSet(key: String, value: String, dryRun: Bool, emit: (String) -> Void) throws {
        var config = try configStore.loadConfig()
        let lowerKey = key.lowercased()
        let trimmedVal = value.trimmingCharacters(in: .whitespacesAndNewlines)

        switch lowerKey {
        case "system-apps", "include-system":
            guard let b = parseBool(trimmedVal) else {
                throw CLIParseError.invalidOptionValue(option: key, value: value, expected: "true or false")
            }
            config.includeSystemApps = b
        case "english-ime", "include-english-ime":
            guard let b = parseBool(trimmedVal) else {
                throw CLIParseError.invalidOptionValue(option: key, value: value, expected: "true or false")
            }
            config.includeEnglishIMEApps = b
        case "naming", "naming-style":
            guard let style = ProxyNamingStyle(rawValue: trimmedVal.lowercased()) else {
                throw CLIParseError.invalidOptionValue(option: key, value: value, expected: "auto, pinyin, or chinese")
            }
            config.namingStyle = style
        case "scan-depth", "max-scan-depth":
            guard let depth = Int(trimmedVal), (0...5).contains(depth) else {
                throw CLIParseError.invalidOptionValue(option: key, value: value, expected: "integer 0..5")
            }
            config.maxScanDepth = depth
        case "output-dir", "output-directory":
            if trimmedVal.lowercased() == "default" {
                config.outputDirectory = nil
            } else {
                let candidateURL = URL(fileURLWithPath: (trimmedVal as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
                try ConfigStore.validateSafeOutputDirectory(candidateURL)
                config.outputDirectory = candidateURL.path
            }
        default:
            throw CLIParseError.invalidOptionValue(
                option: "config set",
                value: key,
                expected: "system-apps, english-ime, naming, scan-depth, or output-dir"
            )
        }

        let prefix = dryRun ? "[DRY-RUN] " : ""
        if !dryRun {
            try configStore.saveConfig(config)
        }
        emit("\(prefix)Updated configuration '\(lowerKey)' = '\(trimmedVal)'. Run `spotpinyin sync` to apply.")
    }

    private func handleConfigReset(dryRun: Bool, emit: (String) -> Void) throws {
        let prefix = dryRun ? "[DRY-RUN] " : ""
        if !dryRun {
            try configStore.saveConfig(UserConfig())
        }
        emit("\(prefix)Reset configuration to defaults. Run `spotpinyin sync` to apply.")
    }

    private func handleList(outputOverride: String?, json: Bool, emit: (String) -> Void) throws {
        let config = try configStore.loadConfig()
        let outputDir = configStore.resolveOutputDirectory(config: config, cliOverride: outputOverride)
        let manifest = try configStore.loadManifest(outputDirectory: outputDir)

        let records = manifest.proxies.values.sorted {
            $0.chineseName.localizedStandardCompare($1.chineseName) == .orderedAscending
        }

        if json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(records)
            emit(String(data: data, encoding: .utf8) ?? "[]")
            return
        }

        if records.isEmpty {
            emit("No synced proxy applications in \(outputDir.path). Run `spotpinyin sync` to generate them.")
            return
        }

        let headers = ["Proxy App", "Chinese Name", "Keywords", "Target Path"]
        let rows = records.map { r in
            let displayKeywords = r.alternateNames.filter { !$0.contains(where: \.isWhitespace) }
            return [
                "\(r.proxyBundleName).app",
                r.chineseName,
                displayKeywords.prefix(6).joined(separator: ", "),
                r.targetPath
            ]
        }
        for line in CLITableFormatter.formatTable(headers: headers, rows: rows) {
            emit(line)
        }
        emit("")
        emit("Managed directory: \(outputDir.path) (\(records.count) proxy app(s))")
    }

    private func handleDoctor(
        outputOverride: String?,
        verifyQuery: String?,
        verifyAll: Bool,
        emit: (String) -> Void
    ) throws -> Int32 {
        let config = try configStore.loadConfig()
        let report = doctorService.runDiagnostics(
            config: config,
            outputDirectoryOverride: outputOverride,
            verifyQuery: verifyQuery,
            verifyAll: verifyAll
        )

        emit("SpotPinyin Doctor Report")
        emit(String(repeating: "-", count: 68))
        for item in report.checks {
            emit("[\(item.status.rawValue)] \(item.name): \(item.detail)")
        }

        if !report.verificationRows.isEmpty {
            emit("")
            emit("Live Spotlight Verification (--verify-all):")
            let headers = ["Application", "Proxy App", "Pinyin", "Initials", "IME (U+2006)", "Signature"]
            let rows = report.verificationRows.map { row in
                [
                    row.chineseName,
                    "\(row.proxyBundleName).app",
                    row.pinyinStatus.rawValue,
                    row.initialsStatus.rawValue,
                    row.imeStatus.rawValue,
                    row.signatureStatus.rawValue
                ]
            }
            for line in CLITableFormatter.formatTable(headers: headers, rows: rows) {
                emit(line)
            }
        }

        if !report.aliasCollisions.isEmpty {
            emit("")
            emit("Shared Short Aliases (use `spotpinyin prefer <alias> <app>` to assign exclusively):")
            for (alias, apps) in report.aliasCollisions.sorted(by: { $0.key < $1.key }) {
                emit("  '\(alias)' -> \(apps.sorted().joined(separator: ", "))")
            }
        }

        return report.hasFailures ? 1 : 0
    }

    private func handleClean(
        outputOverride: String?,
        dryRun: Bool,
        emit: (String) -> Void,
        emitErr: (String) -> Void
    ) throws -> Int32 {
        let config = try configStore.loadConfig()
        let summary = try syncEngine.cleanOrphans(
            config: config,
            outputDirectoryOverride: outputOverride,
            dryRun: dryRun
        )

        if summary.removedPaths.isEmpty && summary.failed.isEmpty {
            emit("No orphaned proxy applications found.")
            return 0
        }

        let prefix = dryRun ? "[DRY-RUN] Would remove" : "Removed"
        if !summary.removedPaths.isEmpty {
            emit("\(prefix) \(summary.removedPaths.count) orphaned proxy application(s):")
            for path in summary.removedPaths {
                emit("  - \(path)")
            }
        }
        if !summary.failed.isEmpty {
            emitErr("Failed: \(summary.failed.count) operation(s):")
            for f in summary.failed {
                emitErr("  ! [\(f.operation)] \(f.path): \(f.reason)")
            }
            return 1
        }
        return 0
    }

    private func handleUninstall(
        outputOverride: String?,
        purge: Bool,
        dryRun: Bool,
        emit: (String) -> Void,
        emitErr: (String) -> Void
    ) throws -> Int32 {
        let config = try configStore.loadConfig()
        let summary = try syncEngine.uninstall(
            config: config,
            outputDirectoryOverride: outputOverride,
            purgeConfig: purge,
            dryRun: dryRun
        )

        if dryRun {
            emit("[DRY-RUN] Would uninstall \(summary.removedPaths.count) SpotPinyin proxy application(s):")
            for path in summary.removedPaths {
                emit("  - \(path)")
            }
            if let purgePath = summary.purgedConfigDirectory {
                emit("[DRY-RUN] Would purge settings file \(purgePath).")
            } else {
                emit("[DRY-RUN] User configuration at \(configStore.configFileURL.path) would be preserved.")
            }
            return 0
        }

        emit("Uninstalled \(summary.removedPaths.count) SpotPinyin proxy application(s).")
        for path in summary.removedPaths {
            emit("  - \(path)")
        }
        if !summary.failed.isEmpty {
            emitErr("Failed: \(summary.failed.count) operation(s):")
            for f in summary.failed {
                emitErr("  ! [\(f.operation)] \(f.path): \(f.reason)")
            }
            return 1
        }
        if let purgePath = summary.purgedConfigDirectory {
            emit("Purged settings file \(purgePath).")
        } else {
            emit("Original applications were not modified. User config preserved at \(configStore.configFileURL.path) (use `--purge` to remove).")
        }
        return 0
    }

    private func handlePinyin(text: String, emit: (String) -> Void) {
        let res = PinyinEngine().convert(text)
        emit("Input:        \(res.sourceText)")
        if res.normalizedSimplifiedText != res.sourceText {
            emit("Simplified:   \(res.normalizedSimplifiedText)")
        }
        emit("Syllables:    \(res.syllables.joined(separator: " "))")
        emit("Full Pinyin:  \(res.fullPinyin)")
        emit("Initials:     \(res.initials)")
        emit("Prefixes:     \(res.prefixes.isEmpty ? "-" : res.prefixes.joined(separator: ", "))")
        if let zhFull = res.pureChineseFullPinyin {
            emit("Chinese Only: \(zhFull) (\(res.pureChineseInitials ?? "-"))")
        }
        if !res.hybridAliases.isEmpty {
            emit("Hybrid:       \(res.hybridAliases.joined(separator: ", "))")
        }
        let imePreview = ChineseIMESegmenter.generateIMEVariants(for: res.fullPinyin.isEmpty ? text : res.fullPinyin)
            .filter { !$0.contains(ChineseIMESegmenter.sixPerEmSpace) }
        emit("IME Splits:   \(imePreview.isEmpty ? "-" : imePreview.joined(separator: " | ")) (+ U+2006 Six-Per-Em Space)")
        emit("Dict Aliases: \(res.dictionaryAliases.isEmpty ? "-" : res.dictionaryAliases.joined(separator: ", "))")
    }

    // MARK: - Formatting & Lookup Helpers

    private func printSyncSummary(
        _ summary: SyncSummary,
        outputDir: URL,
        emit: (String) -> Void,
        emitErr: (String) -> Void
    ) {
        let prefix = summary.dryRun ? "[DRY-RUN] " : ""
        emit("\(prefix)SpotPinyin sync \(summary.dryRun ? "preview" : "complete") -> \(outputDir.path)")
        emit("  Planned:   \(summary.totalPlanned)")
        emit("  Created:   \(summary.created.count)")
        emit("  Updated:   \(summary.updated.count)")
        emit("  Unchanged: \(summary.unchanged.count)")
        emit("  Removed:   \(summary.removedPaths.count)")
        emit("  Failed:    \(summary.failed.count)")

        if !summary.duplicateDisplayNames.isEmpty {
            emit("  Notice:    \(summary.duplicateDisplayNames.count) proxy bundle(s) share display names with original apps (\(summary.duplicateDisplayNames.prefix(5).joined(separator: ", "))\(summary.duplicateDisplayNames.count > 5 ? ", ..." : "")).")
        }

        for plan in summary.created {
            let previewKWs = plan.alternateNames.filter { !$0.contains(ChineseIMESegmenter.sixPerEmSpace) }.prefix(5)
            emit("  + \(plan.proxyBundleName).app -> \(plan.app.bundleURL.path) [\(previewKWs.joined(separator: ", "))]")
        }
        for plan in summary.updated {
            emit("  ~ \(plan.proxyBundleName).app -> \(plan.app.bundleURL.path)")
        }
        for removed in summary.removedPaths {
            emit("  - \(removed)")
        }
        if !summary.hasFailures {
            if summary.dryRun {
                emit("Preview only. No changes saved.")
            } else if let sample = (summary.created + summary.updated + summary.unchanged)
                .first(where: { !$0.app.isSystemApp && !$0.isEnglishIMEBridgeOnly }) ?? summary.unchanged.first ?? summary.created.first ?? summary.updated.first {
                let term = sample.searchTerms.first { $0.lowercased() == sample.initials.lowercased() } ?? sample.proxyBundleName
                emit("After indexing, press ⌘ Space and type '\(term)' for \(sample.chineseName). Check with `spotpinyin doctor --verify-all`.")
            } else {
                emit("No shortcuts selected. Check `spotpinyin config show` or add one with `spotpinyin add <app> <alias>`.")
            }
        }
        for failure in summary.failed {
            emitErr("  ! [\(failure.operation)] \(failure.path): \(failure.reason)")
        }
    }

    private func resolveOverrideKey(query: String, config: UserConfig, emit: (String) -> Void) throws -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CLIParseError.missingArguments(usage: "Provide an app name or bundle identifier.")
        }
        if let existingKey = config.appOverrides.keys.first(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existingKey
        }
        let outDir = configStore.resolveOutputDirectory(config: config)
        let apps = syncEngine.scanner.scanInstalledApps(
            includeSystemApps: true,
            maxDepth: config.maxScanDepth,
            excludedOutputDirectory: outDir,
            extraDirectories: config.additionalScanDirectories
        )
        let matches = apps.filter { SyncEngine.appMatchesIdentifierOrName($0, query: trimmed) }
        if let exact = matches.first(where: { $0.bundleIdentifier.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return exact.bundleIdentifier
        }
        if matches.count > 1 {
            throw CLIParseError.invalidOptionValue(option: "app", value: trimmed,
                expected: "one bundle identifier: " + matches.map(\.bundleIdentifier).sorted().joined(separator: ", "))
        }
        if let matched = matches.first {
            if !config.includeSystemApps && matched.bundleURL.path.hasPrefix("/System/") {
                emit("Note: system apps are excluded. Enable with `spotpinyin config set system-apps true` and sync.")
            }
            return matched.bundleIdentifier
        }
        emit("Note: no installed app matches '\(trimmed)'. This rule stays inactive until a matching app is found. Check the spelling or use its bundle identifier.")
        return trimmed
    }

    private func parseBool(_ raw: String) -> Bool? {
        switch raw.lowercased() {
        case "true", "1", "yes", "on": return true
        case "false", "0", "no", "off": return false
        default: return nil
        }
    }

    public static func helpText() -> String {
        """
        spotpinyin \(version) — Search Chinese apps in Spotlight without switching your keyboard.
        No background processes. No extra permissions. Just Spotlight.

        QUICK START:
          spotpinyin sync --dry-run     Preview the changes, including removals
          spotpinyin sync               Apply saved settings, then try ⌘ Space
          spotpinyin doctor --verify-all

        USAGE:
          spotpinyin <command> [options]

        COMMANDS:
          scan                          Preview discovered apps and generated Pinyin aliases
          sync                          Create or incrementally update Spotlight Pinyin proxy apps
          add <app> <alias...>          Add custom search aliases to an application
          remove <app> [alias...]       Remove custom aliases from an application
          exclude <app>                 Exclude an application from SpotPinyin sync
          include <app>                 Re-include a previously excluded application
          ime <enable|disable> <app...> Enable or disable Chinese-IME bridge for specific English apps
          ime list                      Show global and per-app English IME bridge configuration
          prefer <alias> <app>          Assign a shared short alias (e.g. 'ts') exclusively to one app
          prefer --list / --clear <kw>  List or clear preferred alias ownership rules
          config show                   Display persistent configuration
          config set <key> <value>      Persist settings (system-apps, english-ime, naming, scan-depth, output-dir)
          config reset                  Reset persistent configuration to defaults
          list                          List currently managed proxy bundles in the output directory
          doctor                        Check Spotlight indexing, signatures, orphans & collisions
          clean                         Remove orphaned proxies whose original apps were uninstalled
          uninstall                     Remove SpotPinyin-managed proxy apps in the output directory
          pinyin <text>                 Test Pinyin, Traditional->Simplified, polyphone & IME conversion
          version                       Print version information

        OPTIONS:
          --system / --no-system             One-time override for /System/Applications scanning
          --english-ime / --no-english-ime   One-time override for pure-English app IME bridges
          --naming <auto|pinyin|chinese>     Proxy bundle naming style (default: auto)
          --output-dir <dir>                 Managed proxy directory (default: ~/Applications/SpotPinyin)
          --dry-run                          Preview changes without writing or deleting any files
          --no-sync                          (add/remove/exclude/include/ime/prefer) Save config without syncing
          --force                            Rebuild managed proxy bundles even if fingerprint is unchanged
          --verify <query>                   (doctor) Run a live Spotlight query check for <query>
          --verify-all                       (doctor) Verify Pinyin, Initials, IME (U+2006) & Signature for every proxy
          --purge                            (uninstall) Also delete shared config.json
          --json                             Structured JSON output (scan, list, config show, ime list, prefer --list)
        """
    }
}

public enum CLITableFormatter {
    public static func displayWidth(_ text: String) -> Int {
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

    public static func formatTable(headers: [String], rows: [[String]]) -> [String] {
        var widths = headers.map { displayWidth($0) }
        for row in rows {
            for (idx, col) in row.enumerated() where idx < widths.count {
                widths[idx] = min(44, max(widths[idx], displayWidth(col)))
            }
        }

        var lines: [String] = []
        let headerLine = headers.enumerated().map { idx, col in
            pad(col, toWidth: widths[idx])
        }.joined(separator: "  ")
        lines.append(headerLine)
        lines.append(String(repeating: "-", count: displayWidth(headerLine)))

        for row in rows {
            let line = row.enumerated().map { idx, col in
                let truncated = truncate(col, maxWidth: widths[idx])
                return idx == row.count - 1 ? truncated : pad(truncated, toWidth: widths[idx])
            }.joined(separator: "  ")
            lines.append(line)
        }
        return lines
    }

    private static func pad(_ text: String, toWidth target: Int) -> String {
        let diff = max(0, target - displayWidth(text))
        return text + String(repeating: " ", count: diff)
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
