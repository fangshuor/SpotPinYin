import Foundation
import XCTest
@testable import SpotPinyinCore

enum TestHelpers {
    static func makeTempDirectory(prefix: String = "SpotPinyinTests") throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @discardableResult
    static func makeMockLauncher(in dir: URL, name: String = "SpotPinyinLauncher") throws -> URL {
        let url = dir.appendingPathComponent(name)
        try "#!/bin/sh\nexit 0\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    @discardableResult
    static func createDummyApp(
        in directory: URL,
        bundleFileName: String,
        bundleID: String,
        bundleName: String,
        packageType: String? = "APPL",
        version: String = "1.0.0",
        zhLoctableName: String? = nil,
        zhHantLoctableName: String? = nil,
        zhStringsName: String? = nil,
        alternateNames: [String]? = nil,
        extraPlistEntries: [String: Any] = [:]
    ) throws -> URL {
        let fm = FileManager.default
        let appURL = directory.appendingPathComponent(bundleFileName, isDirectory: true)
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let res = contents.appendingPathComponent("Resources", isDirectory: true)
        try fm.createDirectory(at: res, withIntermediateDirectories: true)

        var plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleName": bundleName,
            "CFBundleDisplayName": bundleName,
            "CFBundleShortVersionString": version
        ]
        if let pkg = packageType {
            plist["CFBundlePackageType"] = pkg
        }
        if let alts = alternateNames {
            plist["CFBundleAlternateNames"] = alts
        }
        for (k, v) in extraPlistEntries {
            plist[k] = v
        }

        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))

        if zhLoctableName != nil || zhHantLoctableName != nil {
            var loctable: [String: Any] = [:]
            if let zh = zhLoctableName {
                loctable["zh_CN"] = ["CFBundleDisplayName": zh]
            }
            if let hant = zhHantLoctableName {
                loctable["zh_TW"] = ["CFBundleDisplayName": hant]
            }
            let data = try PropertyListSerialization.data(fromPropertyList: loctable, format: .binary, options: 0)
            try data.write(to: res.appendingPathComponent("InfoPlist.loctable"))
        }

        if let zhStr = zhStringsName {
            let lproj = res.appendingPathComponent("zh-Hans.lproj", isDirectory: true)
            try fm.createDirectory(at: lproj, withIntermediateDirectories: true)
            let content = "\"CFBundleDisplayName\" = \"\(zhStr)\";\n\"CFBundleName\" = \"\(zhStr)\";\n"
            try content.write(to: lproj.appendingPathComponent("InfoPlist.strings"), atomically: true, encoding: .utf8)
        }

        return appURL
    }
}
