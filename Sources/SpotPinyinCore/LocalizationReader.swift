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

    /// Extracts the Simplified Chinese display name (`CFBundleDisplayName` or `CFBundleName`)
    /// from an app bundle, supporting both modern macOS `InfoPlist.loctable` and `.lproj/InfoPlist.strings`.
    public static func readSimplifiedChineseAppName(bundleURL: URL) -> String? {
        let resourcesURL = bundleURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        let fm = FileManager.default

        // 1. Check modern compiled InfoPlist.loctable (used by macOS system apps in /System/Applications)
        let loctableURL = resourcesURL.appendingPathComponent("InfoPlist.loctable")
        if fm.fileExists(atPath: loctableURL.path),
           let data = try? Data(contentsOf: loctableURL),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            for locale in simplifiedChineseLocales {
                if let dict = plist[locale] as? [String: Any],
                   let name = extractBundleTitle(from: dict) {
                    return name
                }
            }
        }

        // 2. Check standard <locale>.lproj/InfoPlist.strings (binary plist, UTF-8, or UTF-16 .strings)
        for locale in simplifiedChineseLocales {
            let stringsURL = resourcesURL
                .appendingPathComponent("\(locale).lproj", isDirectory: true)
                .appendingPathComponent("InfoPlist.strings")
            guard fm.fileExists(atPath: stringsURL.path),
                  let data = try? Data(contentsOf: stringsURL),
                  let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                  let name = extractBundleTitle(from: plist) else {
                continue
            }
            return name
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
