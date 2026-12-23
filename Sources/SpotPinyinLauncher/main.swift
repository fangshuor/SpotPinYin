import AppKit
import Foundation

enum SpotPinyinLauncherExitCode {
    static let success: Int32 = 0
    static let launchFailed: Int32 = 1
    static let invalidArguments: Int32 = 64 // EX_USAGE
    static let targetNotFound: Int32 = 66   // EX_NOINPUT
    static let launchTimedOut: Int32 = 75   // EX_TEMPFAIL
}

enum SpotPinyinLauncherApp {
    static func loadPlist(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        return plist
    }

    static func resolveInfoDictionary(explicitPlistPath: String? = nil) -> [String: Any]? {
        if let explicit = explicitPlistPath {
            return loadPlist(at: URL(fileURLWithPath: explicit))
        }
        if let dict = Bundle.main.infoDictionary, dict["SpotPinyinTargetBundleID"] != nil || dict["SpotPinyinTargetPath"] != nil {
            return dict
        }
        // Fallback: read ../Info.plist relative to executable
        let execURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let plistURL = execURL
            .deletingLastPathComponent() // MacOS
            .deletingLastPathComponent() // Contents
            .appendingPathComponent("Info.plist")
        return loadPlist(at: plistURL)
    }

    private static func readBundleIdentifier(ofAppAt appURL: URL) -> String? {
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist")
        return loadPlist(at: infoURL)?["CFBundleIdentifier"] as? String
    }

    /// Resolves the target application URL:
    /// 1. Prefers the verified `SpotPinyinTargetPath` recorded at sync time (prevents opening a stale backup copy when multiple copies share a Bundle ID).
    /// 2. Falls back to `NSWorkspace.shared.urlForApplication(withBundleIdentifier:)` if the app was moved or renamed.
    static func resolveTargetAppURL(info: [String: Any]) -> URL? {
        let fm = FileManager.default
        let expectedBundleID = (info["SpotPinyinTargetBundleID"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let recordedPath = (info["SpotPinyinTargetPath"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !recordedPath.isEmpty,
           fm.fileExists(atPath: recordedPath) {
            let recordedURL = URL(fileURLWithPath: recordedPath)
            if let expected = expectedBundleID, !expected.isEmpty {
                if let actualBID = readBundleIdentifier(ofAppAt: recordedURL),
                   actualBID.caseInsensitiveCompare(expected) == .orderedSame {
                    return recordedURL
                }
            } else {
                return recordedURL
            }
        }

        guard let expected = expectedBundleID, !expected.isEmpty else { return nil }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: expected),
           readBundleIdentifier(ofAppAt: url)?.caseInsensitiveCompare(expected) == .orderedSame {
            return url
        }

        // LaunchServices may be unavailable or still refreshing after an app moves.
        for folder in ["/System/Applications", "/System/Applications/Utilities",
                       "/Applications", fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path] {
            let root = URL(fileURLWithPath: folder, isDirectory: true)
            guard let apps = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                        options: .skipsHiddenFiles) else { continue }
            if let match = apps.first(where: {
                $0.pathExtension.lowercased() == "app" &&
                readBundleIdentifier(ofAppAt: $0)?.caseInsensitiveCompare(expected) == .orderedSame
            }) { return match }
        }

        return nil
    }

    private static func showMissingTargetAlertIfInteractive(info: [String: Any], suppressAlert: Bool) {
        let appTitle = (info["SpotPinyinChineseName"] as? String)
            ?? (info["CFBundleDisplayName"] as? String)
            ?? (info["SpotPinyinTargetBundleID"] as? String)
            ?? "Target Application"
        fputs("SpotPinyinLauncher: Target application '\(appTitle)' could not be found. Run `spotpinyin clean` to remove stale proxies.\n", stderr)

        guard !suppressAlert else { return }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Cannot Open “\(appTitle)”"
        alert.informativeText = "The original application appears to have been moved or uninstalled. Run `spotpinyin clean` or `spotpinyin sync` in Terminal to refresh your Spotlight Pinyin shortcuts."
        alert.addButton(withTitle: "OK")
        _ = alert.runModal()
    }

    static func run() -> Never {
        let args = Array(CommandLine.arguments.dropFirst())
        var explicitPlist: String? = nil
        var resolveOnly = false
        var suppressAlert = false
        var timeoutSeconds: TimeInterval = 5.0

        var idx = 0
        while idx < args.count {
            switch args[idx] {
            case "--resolve-only":
                resolveOnly = true
                suppressAlert = true
            case "--no-alert":
                suppressAlert = true
            case "--plist":
                guard idx + 1 < args.count else {
                    fputs("SpotPinyinLauncher: Missing value for --plist\n", stderr)
                    exit(SpotPinyinLauncherExitCode.invalidArguments)
                }
                explicitPlist = args[idx + 1]
                idx += 1
            case "--timeout":
                guard idx + 1 < args.count, let val = Double(args[idx + 1]), val.isFinite, val > 0 else {
                    fputs("SpotPinyinLauncher: Invalid --timeout\n", stderr)
                    exit(SpotPinyinLauncherExitCode.invalidArguments)
                }
                timeoutSeconds = val
                idx += 1
            default:
                // Ignore macOS LaunchServices `-psn_...` process serial number argument
                if !args[idx].hasPrefix("-psn_") {
                    fputs("SpotPinyinLauncher: Unknown argument '\(args[idx])'\n", stderr)
                    exit(SpotPinyinLauncherExitCode.invalidArguments)
                }
            }
            idx += 1
        }

        guard let info = resolveInfoDictionary(explicitPlistPath: explicitPlist) else {
            fputs("SpotPinyinLauncher: Could not read proxy Info.plist.\n", stderr)
            exit(SpotPinyinLauncherExitCode.targetNotFound)
        }

        guard let targetURL = resolveTargetAppURL(info: info) else {
            showMissingTargetAlertIfInteractive(info: info, suppressAlert: suppressAlert)
            exit(SpotPinyinLauncherExitCode.targetNotFound)
        }

        if resolveOnly {
            print(targetURL.path)
            exit(SpotPinyinLauncherExitCode.success)
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.promptsUserIfNeeded = true

        var finished = false
        var callbackExitCode: Int32 = SpotPinyinLauncherExitCode.launchTimedOut

        NSWorkspace.shared.openApplication(at: targetURL, configuration: config) { _, error in
            if let error = error {
                fputs("SpotPinyinLauncher: Failed to open \(targetURL.path): \(error.localizedDescription)\n", stderr)
                callbackExitCode = SpotPinyinLauncherExitCode.launchFailed
            } else {
                callbackExitCode = SpotPinyinLauncherExitCode.success
            }
            finished = true
            CFRunLoopStop(CFRunLoopGetMain())
        }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while !finished && Date() < deadline {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }

        if !finished {
            fputs("SpotPinyinLauncher: Timed out waiting (\(timeoutSeconds)s) for \(targetURL.path) to launch.\n", stderr)
            exit(SpotPinyinLauncherExitCode.launchTimedOut)
        }

        exit(callbackExitCode)
    }
}

SpotPinyinLauncherApp.run()
