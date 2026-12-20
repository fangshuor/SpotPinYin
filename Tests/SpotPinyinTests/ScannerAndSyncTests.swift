import XCTest
@testable import SpotPinyinCore

final class ScannerAndSyncTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpotPinyinTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot = tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testLocalizationReaderSupportsBothLoctableAndInfoPlistStrings() throws {
        let fm = FileManager.default

        // 1. Mock modern Apple system app using InfoPlist.loctable
        let sysApp = tempRoot.appendingPathComponent("Activity Monitor.app", isDirectory: true)
        let sysRes = sysApp.appendingPathComponent("Contents/Resources", isDirectory: true)
        try fm.createDirectory(at: sysRes, withIntermediateDirectories: true)
        let loctable: [String: Any] = [
            "en": ["CFBundleName": "Activity Monitor"],
            "zh_CN": ["CFBundleName": "活动监视器"]
        ]
        let loctableData = try PropertyListSerialization.data(fromPropertyList: loctable, format: .binary, options: 0)
        try loctableData.write(to: sysRes.appendingPathComponent("InfoPlist.loctable"))

        XCTAssertEqual(LocalizationReader.readSimplifiedChineseAppName(bundleURL: sysApp), "活动监视器")

        // 2. Mock third-party app using zh-Hans.lproj/InfoPlist.strings
        let thirdPartyApp = tempRoot.appendingPathComponent("WeChat.app", isDirectory: true)
        let zhLproj = thirdPartyApp.appendingPathComponent("Contents/Resources/zh-Hans.lproj", isDirectory: true)
        try fm.createDirectory(at: zhLproj, withIntermediateDirectories: true)
        let stringsContent = "\"CFBundleDisplayName\" = \"微信\";\n\"CFBundleName\" = \"微信\";\n"
        try stringsContent.write(to: zhLproj.appendingPathComponent("InfoPlist.strings"), atomically: true, encoding: .utf8)

        XCTAssertEqual(LocalizationReader.readSimplifiedChineseAppName(bundleURL: thirdPartyApp), "微信")
    }

    func testSmartZeroDuplicateNamingAndEndToEndSync() throws {
        let fm = FileManager.default
        let appsDir = tempRoot.appendingPathComponent("MockApps", isDirectory: true)
        let outDir = tempRoot.appendingPathComponent("ProxyOut", isDirectory: true)
        let cfgDir = tempRoot.appendingPathComponent("Config", isDirectory: true)
        try fm.createDirectory(at: appsDir, withIntermediateDirectories: true)

        // App 1: Native Chinese bundle name (indexed in Chinese as "哔哩哔哩")
        let biliURL = try createDummyApp(
            in: appsDir,
            bundleFileName: "哔哩哔哩.app",
            bundleID: "com.bilibili.bilibiliPC",
            bundleName: "哔哩哔哩",
            zhLoctableName: nil
        )

        // App 2: English bundle name on English macOS with zh-Hans localization ("WeChat" -> "微信")
        _ = try createDummyApp(
            in: appsDir,
            bundleFileName: "WeChat.app",
            bundleID: "com.tencent.xinWeChat",
            bundleName: "WeChat",
            zhLoctableName: "微信"
        )

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir)
        let scanner = AppScanner()
        let discovered = scanner.scan(directories: [appsDir], excludedOutputDirectory: outDir)
        XCTAssertEqual(discovered.count, 2)

        // Provide a mock executable launcher for isolated test speed & determinism
        let fakeLauncher = tempRoot.appendingPathComponent("SpotPinyinLauncher")
        try "#!/bin/sh\nexit 0\n".write(to: fakeLauncher, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeLauncher.path)

        let generator = ProxyGenerator(explicitLauncherURL: fakeLauncher)
        let engine = SyncEngine(scanner: scanner, proxyGenerator: generator, configStore: store)
        let config = UserConfig()

        let plans = engine.buildPlans(apps: discovered, config: config)
        XCTAssertEqual(plans.count, 2)

        // Verify Smart Auto Naming:
        // 1) 哔哩哔哩.app (already Chinese) -> Proxy named "Bilibili", does NOT include "哔哩哔哩" in alternateNames
        let biliPlan = try XCTUnwrap(plans.first(where: { $0.app.bundleIdentifier == "com.bilibili.bilibiliPC" }))
        XCTAssertEqual(biliPlan.proxyBundleName, "Bilibili")
        XCTAssertTrue(biliPlan.alternateNames.contains("bilibili"))
        XCTAssertTrue(biliPlan.alternateNames.contains("blbl"))
        XCTAssertTrue(biliPlan.alternateNames.contains("bili"))
        XCTAssertTrue(biliPlan.alternateNames.contains("b站"))
        XCTAssertFalse(biliPlan.alternateNames.contains("哔哩哔哩"))

        // 2) WeChat.app (English display name) -> Proxy named "微信", does NOT include "WeChat" in alternateNames
        let wechatPlan = try XCTUnwrap(plans.first(where: { $0.app.bundleIdentifier == "com.tencent.xinWeChat" }))
        XCTAssertEqual(wechatPlan.proxyBundleName, "微信")
        XCTAssertTrue(wechatPlan.alternateNames.contains("weixin"))
        XCTAssertTrue(wechatPlan.alternateNames.contains("wx"))
        XCTAssertFalse(wechatPlan.alternateNames.map { $0.lowercased() }.contains("wechat"))

        // Apply initial sync
        let firstSync = try engine.applyPlans(plans, outputDirectory: outDir)
        XCTAssertEqual(firstSync.created.count, 2)
        XCTAssertEqual(firstSync.unchanged.count, 0)

        let biliProxyURL = outDir.appendingPathComponent("Bilibili.app")
        let wechatProxyURL = outDir.appendingPathComponent("微信.app")
        XCTAssertTrue(fm.fileExists(atPath: biliProxyURL.path))
        XCTAssertTrue(fm.fileExists(atPath: wechatProxyURL.path))

        // Verify ad-hoc codesign validity on generated proxy bundle
        let verifySign = ProcessRunner.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", biliProxyURL.path])
        XCTAssertEqual(verifySign.exitCode, 0, "codesign verification failed: \(verifySign.output)")

        // Second sync without changes -> 100% incremental no-op
        let secondSync = try engine.applyPlans(plans, outputDirectory: outDir)
        XCTAssertEqual(secondSync.created.count, 0)
        XCTAssertEqual(secondSync.updated.count, 0)
        XCTAssertEqual(secondSync.unchanged.count, 2)

        // Simulate uninstalling 哔哩哔哩.app and running cleanOrphans
        try fm.removeItem(at: biliURL)
        let cleaned = try engine.cleanOrphans(config: config)
        XCTAssertEqual(cleaned.count, 1)
        XCTAssertFalse(fm.fileExists(atPath: biliProxyURL.path))
        XCTAssertTrue(fm.fileExists(atPath: wechatProxyURL.path))

        // Full uninstall removes remaining SpotPinyin proxy and restores state
        let uninstalled = try engine.uninstall(config: config, purgeConfig: true)
        XCTAssertEqual(uninstalled.count, 1)
        XCTAssertFalse(fm.fileExists(atPath: wechatProxyURL.path))
    }

    private func createDummyApp(
        in directory: URL,
        bundleFileName: String,
        bundleID: String,
        bundleName: String,
        zhLoctableName: String?
    ) throws -> URL {
        let fm = FileManager.default
        let appURL = directory.appendingPathComponent(bundleFileName, isDirectory: true)
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let res = contents.appendingPathComponent("Resources", isDirectory: true)
        try fm.createDirectory(at: res, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleName": bundleName,
            "CFBundleDisplayName": bundleName,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0.0"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))

        if let zh = zhLoctableName {
            let loctable: [String: Any] = ["zh_CN": ["CFBundleDisplayName": zh]]
            let data = try PropertyListSerialization.data(fromPropertyList: loctable, format: .binary, options: 0)
            try data.write(to: res.appendingPathComponent("InfoPlist.loctable"))
        }

        return appURL
    }
}
