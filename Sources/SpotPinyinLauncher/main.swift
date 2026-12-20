import AppKit
import Foundation

enum SpotPinyinLauncherApp {
    static func resolveInfoDictionary() -> [String: Any]? {
        if let dict = Bundle.main.infoDictionary, dict["SpotPinyinTargetBundleID"] != nil {
            return dict
        }
        // Fallback: read ../Info.plist relative to executable
        let execURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let plistURL = execURL
            .deletingLastPathComponent() // MacOS
            .deletingLastPathComponent() // Contents
            .appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        return plist
    }

    static func resolveTargetAppURL(info: [String: Any]) -> URL? {
        let fm = FileManager.default

        if let bundleID = info["SpotPinyinTargetBundleID"] as? String,
           !bundleID.isEmpty,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           fm.fileExists(atPath: url.path) {
            return url
        }

        if let path = info["SpotPinyinTargetPath"] as? String,
           !path.isEmpty,
           fm.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }

        return nil
    }

    static func run() -> Never {
        guard let info = resolveInfoDictionary(),
              let targetURL = resolveTargetAppURL(info: info) else {
            fputs("SpotPinyinLauncher: Target application could not be found.\n", stderr)
            exit(1)
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.promptsUserIfNeeded = true

        var finished = false
        var exitCode: Int32 = 0

        NSWorkspace.shared.openApplication(at: targetURL, configuration: config) { _, error in
            if let error = error {
                fputs("SpotPinyinLauncher: Failed to open \(targetURL.path): \(error.localizedDescription)\n", stderr)
                exitCode = 1
            }
            finished = true
            CFRunLoopStop(CFRunLoopGetMain())
        }

        let deadline = Date().addingTimeInterval(3.0)
        while !finished && Date() < deadline {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }

        exit(exitCode)
    }
}

SpotPinyinLauncherApp.run()
