import Foundation

public enum CLIParseError: LocalizedError, Equatable {
    case unknownSubcommand(String)
    case unknownOption(option: String, subcommand: String)
    case missingOptionValue(option: String)
    case invalidOptionValue(option: String, value: String, expected: String)
    case conflictingOptions(String, String)
    case missingArguments(usage: String)
    case unexpectedArguments(subcommand: String, extra: [String])

    public var errorDescription: String? {
        switch self {
        case .unknownSubcommand(let cmd):
            return "Unknown command '\(cmd)'. Run `spotpinyin --help` for usage."
        case .unknownOption(let opt, let sub):
            return "Unknown or unsupported option '\(opt)' for `spotpinyin \(sub)`."
        case .missingOptionValue(let opt):
            return "Option '\(opt)' requires a value."
        case .invalidOptionValue(let opt, let val, let expected):
            return "Invalid value '\(val)' for '\(opt)'. Expected: \(expected)."
        case .conflictingOptions(let a, let b):
            return "Conflicting options '\(a)' and '\(b)' cannot be used together."
        case .missingArguments(let usage):
            return "Missing required arguments. Usage: \(usage)"
        case .unexpectedArguments(let sub, let extra):
            return "Unexpected arguments for `spotpinyin \(sub)`: \(extra.joined(separator: " "))"
        }
    }
}

public enum ParsedCommand: Equatable, Sendable {
    case help
    case version
    case scan(includeSystem: Bool?, includeEnglishIME: Bool?, namingStyle: ProxyNamingStyle?, outputDir: String?, json: Bool)
    case sync(includeSystem: Bool?, includeEnglishIME: Bool?, namingStyle: ProxyNamingStyle?, outputDir: String?, dryRun: Bool, force: Bool)
    case add(target: String, aliases: [String], dryRun: Bool, noSync: Bool)
    case remove(target: String, aliases: [String], dryRun: Bool, noSync: Bool)
    case setExcluded(target: String, excluded: Bool, dryRun: Bool, noSync: Bool)
    case imeList(json: Bool)
    case imeSet(enabled: Bool, targets: [String], dryRun: Bool, noSync: Bool)
    case preferList(json: Bool)
    case preferSet(alias: String, target: String, dryRun: Bool, noSync: Bool)
    case preferClear(alias: String, dryRun: Bool, noSync: Bool)
    case configShow(json: Bool)
    case configSet(key: String, value: String, dryRun: Bool)
    case configReset(dryRun: Bool)
    case list(outputDir: String?, json: Bool)
    case doctor(outputDir: String?, verifyQuery: String?, verifyAll: Bool)
    case clean(outputDir: String?, dryRun: Bool)
    case uninstall(outputDir: String?, purge: Bool, dryRun: Bool)
    case pinyin(text: String)
}

public enum CLIParser {
    private struct RawTokens {
        let flags: Set<String>
        let values: [String: String]
        let positionals: [String]
    }

    public static func parse(_ arguments: [String]) throws -> ParsedCommand {
        guard let first = arguments.first else {
            return .help
        }

        let rest = Array(arguments.dropFirst())

        switch first {
        case "help", "--help", "-h":
            if !rest.isEmpty {
                throw CLIParseError.unexpectedArguments(subcommand: "help", extra: rest)
            }
            return .help

        case "version", "--version", "-v":
            if !rest.isEmpty {
                throw CLIParseError.unexpectedArguments(subcommand: "version", extra: rest)
            }
            return .version

        case "scan":
            let t = try tokenize(
                rest,
                subcommand: "scan",
                allowedFlags: ["--system", "--no-system", "--english-ime", "--no-english-ime", "--json", "--help", "-h"],
                allowedValueOptions: ["--naming", "--output-dir"]
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            if !t.positionals.isEmpty {
                throw CLIParseError.unexpectedArguments(subcommand: "scan", extra: t.positionals)
            }
            let sys = try resolveBoolPair(t.flags, trueFlag: "--system", falseFlag: "--no-system")
            let ime = try resolveBoolPair(t.flags, trueFlag: "--english-ime", falseFlag: "--no-english-ime")
            let naming = try parseNaming(t.values["--naming"])
            return .scan(includeSystem: sys, includeEnglishIME: ime, namingStyle: naming, outputDir: t.values["--output-dir"], json: t.flags.contains("--json"))

        case "sync":
            let t = try tokenize(
                rest,
                subcommand: "sync",
                allowedFlags: ["--system", "--no-system", "--english-ime", "--no-english-ime", "--dry-run", "--force", "--help", "-h"],
                allowedValueOptions: ["--naming", "--output-dir"]
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            if !t.positionals.isEmpty {
                throw CLIParseError.unexpectedArguments(subcommand: "sync", extra: t.positionals)
            }
            let sys = try resolveBoolPair(t.flags, trueFlag: "--system", falseFlag: "--no-system")
            let ime = try resolveBoolPair(t.flags, trueFlag: "--english-ime", falseFlag: "--no-english-ime")
            let naming = try parseNaming(t.values["--naming"])
            return .sync(
                includeSystem: sys,
                includeEnglishIME: ime,
                namingStyle: naming,
                outputDir: t.values["--output-dir"],
                dryRun: t.flags.contains("--dry-run"),
                force: t.flags.contains("--force")
            )

        case "add":
            let t = try tokenize(
                rest,
                subcommand: "add",
                allowedFlags: ["--dry-run", "--no-sync", "--help", "-h"],
                allowedValueOptions: []
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            guard t.positionals.count >= 2 else {
                throw CLIParseError.missingArguments(usage: "spotpinyin add <app-name-or-bundle-id> <alias1> [alias2 ...] [--dry-run] [--no-sync]")
            }
            let aliases = Array(t.positionals.dropFirst())
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard !aliases.isEmpty else {
                throw CLIParseError.missingArguments(usage: "spotpinyin add <app-name-or-bundle-id> <alias1> [alias2 ...]")
            }
            return .add(target: t.positionals[0], aliases: aliases, dryRun: t.flags.contains("--dry-run"), noSync: t.flags.contains("--no-sync"))

        case "remove", "rm":
            let t = try tokenize(
                rest,
                subcommand: first,
                allowedFlags: ["--dry-run", "--no-sync", "--help", "-h"],
                allowedValueOptions: []
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            guard let target = t.positionals.first else {
                throw CLIParseError.missingArguments(usage: "spotpinyin remove <app-name-or-bundle-id> [alias1 ...] [--dry-run] [--no-sync]")
            }
            return .remove(
                target: target,
                aliases: Array(t.positionals.dropFirst()),
                dryRun: t.flags.contains("--dry-run"),
                noSync: t.flags.contains("--no-sync")
            )

        case "exclude", "include":
            let excluded = (first == "exclude")
            let t = try tokenize(
                rest,
                subcommand: first,
                allowedFlags: ["--dry-run", "--no-sync", "--help", "-h"],
                allowedValueOptions: []
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            guard t.positionals.count == 1 else {
                if t.positionals.isEmpty {
                    throw CLIParseError.missingArguments(usage: "spotpinyin \(first) <app-name-or-bundle-id> [--dry-run] [--no-sync]")
                }
                throw CLIParseError.unexpectedArguments(subcommand: first, extra: Array(t.positionals.dropFirst()))
            }
            return .setExcluded(target: t.positionals[0], excluded: excluded, dryRun: t.flags.contains("--dry-run"), noSync: t.flags.contains("--no-sync"))

        case "ime":
            let t = try tokenize(
                rest,
                subcommand: "ime",
                allowedFlags: ["--dry-run", "--no-sync", "--json", "--help", "-h"],
                allowedValueOptions: []
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            guard let action = t.positionals.first?.lowercased() else {
                throw CLIParseError.missingArguments(usage: "spotpinyin ime <enable|disable|list> [app ...]")
            }
            let targets = Array(t.positionals.dropFirst())
            switch action {
            case "list", "ls":
                if !targets.isEmpty {
                    throw CLIParseError.unexpectedArguments(subcommand: "ime list", extra: targets)
                }
                if t.flags.contains("--dry-run") || t.flags.contains("--no-sync") {
                    throw CLIParseError.unknownOption(option: t.flags.contains("--dry-run") ? "--dry-run" : "--no-sync", subcommand: "ime list")
                }
                return .imeList(json: t.flags.contains("--json"))
            case "enable", "disable":
                if t.flags.contains("--json") {
                    throw CLIParseError.unknownOption(option: "--json", subcommand: "ime \(action)")
                }
                guard !targets.isEmpty else {
                    throw CLIParseError.missingArguments(usage: "spotpinyin ime \(action) <app1> [app2 ...] [--dry-run] [--no-sync]")
                }
                return .imeSet(
                    enabled: action == "enable",
                    targets: targets,
                    dryRun: t.flags.contains("--dry-run"),
                    noSync: t.flags.contains("--no-sync")
                )
            default:
                throw CLIParseError.missingArguments(usage: "spotpinyin ime <enable|disable|list> [app ...]")
            }

        case "prefer":
            let t = try tokenize(
                rest,
                subcommand: "prefer",
                allowedFlags: ["--list", "--dry-run", "--no-sync", "--json", "--help", "-h"],
                allowedValueOptions: ["--clear"]
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            if t.flags.contains("--list") {
                if t.values["--clear"] != nil {
                    throw CLIParseError.conflictingOptions("--list", "--clear")
                }
                if !t.positionals.isEmpty {
                    throw CLIParseError.unexpectedArguments(subcommand: "prefer --list", extra: t.positionals)
                }
                return .preferList(json: t.flags.contains("--json"))
            }
            if let aliasToClear = t.values["--clear"] {
                if !t.positionals.isEmpty {
                    throw CLIParseError.unexpectedArguments(subcommand: "prefer --clear", extra: t.positionals)
                }
                return .preferClear(alias: aliasToClear, dryRun: t.flags.contains("--dry-run"), noSync: t.flags.contains("--no-sync"))
            }
            guard t.positionals.count == 2 else {
                if t.positionals.count < 2 {
                    throw CLIParseError.missingArguments(usage: "spotpinyin prefer <alias> <app-name-or-bundle-id> [--dry-run] [--no-sync]")
                }
                throw CLIParseError.unexpectedArguments(subcommand: "prefer", extra: Array(t.positionals.dropFirst(2)))
            }
            return .preferSet(
                alias: t.positionals[0],
                target: t.positionals[1],
                dryRun: t.flags.contains("--dry-run"),
                noSync: t.flags.contains("--no-sync")
            )

        case "config":
            let t = try tokenize(
                rest,
                subcommand: "config",
                allowedFlags: ["--dry-run", "--json", "--help", "-h"],
                allowedValueOptions: []
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            let action = t.positionals.first?.lowercased() ?? "show"
            switch action {
            case "show":
                if t.positionals.count > 1 {
                    throw CLIParseError.unexpectedArguments(subcommand: "config show", extra: Array(t.positionals.dropFirst()))
                }
                if t.flags.contains("--dry-run") {
                    throw CLIParseError.unknownOption(option: "--dry-run", subcommand: "config show")
                }
                return .configShow(json: t.flags.contains("--json"))
            case "set":
                if t.flags.contains("--json") {
                    throw CLIParseError.unknownOption(option: "--json", subcommand: "config set")
                }
                guard t.positionals.count == 3 else {
                    throw CLIParseError.missingArguments(usage: "spotpinyin config set <system-apps|english-ime|naming|output-dir|scan-depth> <value> [--dry-run]")
                }
                return .configSet(key: t.positionals[1], value: t.positionals[2], dryRun: t.flags.contains("--dry-run"))
            case "reset":
                if t.positionals.count > 1 {
                    throw CLIParseError.unexpectedArguments(subcommand: "config reset", extra: Array(t.positionals.dropFirst()))
                }
                return .configReset(dryRun: t.flags.contains("--dry-run"))
            default:
                throw CLIParseError.missingArguments(usage: "spotpinyin config <show|set|reset>")
            }

        case "list", "ls":
            let t = try tokenize(
                rest,
                subcommand: first,
                allowedFlags: ["--json", "--help", "-h"],
                allowedValueOptions: ["--output-dir"]
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            if !t.positionals.isEmpty {
                throw CLIParseError.unexpectedArguments(subcommand: first, extra: t.positionals)
            }
            return .list(outputDir: t.values["--output-dir"], json: t.flags.contains("--json"))

        case "doctor":
            let t = try tokenize(
                rest,
                subcommand: "doctor",
                allowedFlags: ["--verify-all", "--help", "-h"],
                allowedValueOptions: ["--verify", "--output-dir"]
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            if !t.positionals.isEmpty {
                throw CLIParseError.unexpectedArguments(subcommand: "doctor", extra: t.positionals)
            }
            return .doctor(
                outputDir: t.values["--output-dir"],
                verifyQuery: t.values["--verify"],
                verifyAll: t.flags.contains("--verify-all")
            )

        case "clean":
            let t = try tokenize(
                rest,
                subcommand: "clean",
                allowedFlags: ["--dry-run", "--help", "-h"],
                allowedValueOptions: ["--output-dir"]
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            if !t.positionals.isEmpty {
                throw CLIParseError.unexpectedArguments(subcommand: "clean", extra: t.positionals)
            }
            return .clean(outputDir: t.values["--output-dir"], dryRun: t.flags.contains("--dry-run"))

        case "uninstall":
            let t = try tokenize(
                rest,
                subcommand: "uninstall",
                allowedFlags: ["--purge", "--dry-run", "--help", "-h"],
                allowedValueOptions: ["--output-dir"]
            )
            if t.flags.contains("--help") || t.flags.contains("-h") { return .help }
            if !t.positionals.isEmpty {
                throw CLIParseError.unexpectedArguments(subcommand: "uninstall", extra: t.positionals)
            }
            return .uninstall(
                outputDir: t.values["--output-dir"],
                purge: t.flags.contains("--purge"),
                dryRun: t.flags.contains("--dry-run")
            )

        case "pinyin":
            if rest.contains("--help") || rest.contains("-h") {
                return .help
            }
            for token in rest where token.hasPrefix("-") {
                throw CLIParseError.unknownOption(option: token, subcommand: "pinyin")
            }
            let text = rest.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                throw CLIParseError.missingArguments(usage: "spotpinyin pinyin <text>")
            }
            return .pinyin(text: text)

        default:
            if first.hasPrefix("-") {
                throw CLIParseError.unknownOption(option: first, subcommand: "")
            }
            throw CLIParseError.unknownSubcommand(first)
        }
    }

    // MARK: - Strict Tokenizer

    private static func tokenize(
        _ args: [String],
        subcommand: String,
        allowedFlags: Set<String>,
        allowedValueOptions: Set<String>
    ) throws -> RawTokens {
        var flags = Set<String>()
        var values: [String: String] = [:]
        var positionals: [String] = []
        var parsingOptions = true

        var i = 0
        while i < args.count {
            let arg = args[i]
            if parsingOptions && arg == "--" {
                parsingOptions = false
                i += 1
                continue
            }

            if parsingOptions && arg.hasPrefix("-") && arg != "-" {
                if let eqIdx = arg.firstIndex(of: "=") {
                    let key = String(arg[..<eqIdx])
                    let val = String(arg[arg.index(after: eqIdx)...])
                    guard allowedValueOptions.contains(key) else {
                        throw CLIParseError.unknownOption(option: key, subcommand: subcommand)
                    }
                    guard !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        throw CLIParseError.missingOptionValue(option: key)
                    }
                    guard values[key] == nil else {
                        throw CLIParseError.conflictingOptions(key, key)
                    }
                    values[key] = val
                } else if allowedValueOptions.contains(arg) {
                    guard i + 1 < args.count else {
                        throw CLIParseError.missingOptionValue(option: arg)
                    }
                    let next = args[i + 1]
                    if next.hasPrefix("-") || next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        throw CLIParseError.missingOptionValue(option: arg)
                    }
                    guard values[arg] == nil else {
                        throw CLIParseError.conflictingOptions(arg, arg)
                    }
                    values[arg] = next
                    i += 1
                } else if allowedFlags.contains(arg) {
                    flags.insert(arg)
                } else {
                    throw CLIParseError.unknownOption(option: arg, subcommand: subcommand)
                }
            } else {
                positionals.append(arg)
            }
            i += 1
        }

        return RawTokens(flags: flags, values: values, positionals: positionals)
    }

    private static func resolveBoolPair(_ flags: Set<String>, trueFlag: String, falseFlag: String) throws -> Bool? {
        let hasTrue = flags.contains(trueFlag)
        let hasFalse = flags.contains(falseFlag)
        if hasTrue && hasFalse {
            throw CLIParseError.conflictingOptions(trueFlag, falseFlag)
        }
        if hasTrue { return true }
        if hasFalse { return false }
        return nil
    }

    private static func parseNaming(_ raw: String?) throws -> ProxyNamingStyle? {
        guard let raw = raw else { return nil }
        guard let style = ProxyNamingStyle(rawValue: raw.lowercased()) else {
            throw CLIParseError.invalidOptionValue(option: "--naming", value: raw, expected: "auto, pinyin, or chinese")
        }
        return style
    }
}
