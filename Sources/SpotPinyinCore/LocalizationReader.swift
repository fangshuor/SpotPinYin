import Foundation

public enum LocalizationReader {
    private static let simplifiedChineseLocales = [
        "zh_CN",
        "zh-Hans",
        "zh_Hans",
        "zh-Hans-CN",
        "zh_Hans_CN",
        "zh"
    ]

    private static let traditionalChineseLocales = [
        "zh_TW",
        "zh-Hant",
        "zh_Hant",
        "zh_HK",
        "zh-Hant-TW",
        "zh-Hant-HK",
        "zh_Hant_TW",
        "zh_Hant_HK"
    ]

    /// Extracts the Chinese display name (`CFBundleDisplayName` or `CFBundleName`) from an app bundle,
    /// preferring Simplified Chinese and falling back to Traditional Chinese, supporting both
    /// modern macOS `InfoPlist.loctable` and `<locale>.lproj/InfoPlist.strings`.
    public static func readSimplifiedChineseAppName(bundleURL: URL) -> String? {
        let resourcesURL = bundleURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        let fm = FileManager.default
        let orderedLocales = simplifiedChineseLocales + traditionalChineseLocales

        // 1. Check modern compiled InfoPlist.loctable (used by macOS system apps in /System/Applications)
        let loctableURL = resourcesURL.appendingPathComponent("InfoPlist.loctable")
        if fm.fileExists(atPath: loctableURL.path),
           let data = try? Data(contentsOf: loctableURL),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            for locale in orderedLocales {
                if let dict = plist[locale] as? [String: Any],
                   let name = extractBundleTitle(from: dict) {
                    return name
                }
            }
        }

        // 2. Check standard <locale>.lproj/InfoPlist.strings (binary plist, XML, UTF-8, or UTF-16 .strings)
        for locale in orderedLocales {
            let stringsURL = resourcesURL
                .appendingPathComponent("\(locale).lproj", isDirectory: true)
                .appendingPathComponent("InfoPlist.strings")
            guard fm.fileExists(atPath: stringsURL.path) else { continue }
            let parsedDict: [String: Any]?
            if let data = try? Data(contentsOf: stringsURL),
               let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
                parsedDict = plist
            } else {
                parsedDict = NSDictionary(contentsOf: stringsURL) as? [String: Any]
            }
            if let dict = parsedDict, let name = extractBundleTitle(from: dict) {
                return name
            }
        }

        return nil
    }

    private static func extractBundleTitle(from dict: [String: Any]) -> String? {
        if let display = (dict["CFBundleDisplayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !display.isEmpty {
            return display
        }
        if let name = (dict["CFBundleName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            return name
        }
        return nil
    }
}
