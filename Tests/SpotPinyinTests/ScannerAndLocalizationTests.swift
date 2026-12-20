import XCTest
@testable import SpotPinyinCore

final class ScannerAndLocalizationTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = try TestHelpers.makeTempDirectory(prefix: "ScannerTests")
    }

    override func tearDownWithError() throws {
        if let tempRoot = tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testReadsSimplifiedChineseFromInfoPlistLoctable() throws {
        let app = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "Activity Monitor.app",
            bundleID: "com.apple.ActivityMonitor",
            bundleName: "Activity Monitor",
            zhLoctableName: "活动监视器"
        )
        XCTAssertEqual(LocalizationReader.readSimplifiedChineseAppName(bundleURL: app), "活动监视器")
    }

    func testReadsSimplifiedChineseFromZhHansLprojStrings() throws {
        let app = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "WeChat.app",
            bundleID: "com.tencent.xinWeChat",
            bundleName: "WeChat",
            zhStringsName: "微信"
        )
        XCTAssertEqual(LocalizationReader.readSimplifiedChineseAppName(bundleURL: app), "微信")
    }

    func testFallsBackToTraditionalChineseLoctableWhenSimplifiedAbsent() throws {
        let app = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "MusicTW.app",
            bundleID: "com.example.musictw",
            bundleName: "MusicTW",
            zhHantLoctableName: "網易雲音樂"
        )
        XCTAssertEqual(LocalizationReader.readSimplifiedChineseAppName(bundleURL: app), "網易雲音樂")
    }

    func testPrefersSimplifiedOverTraditionalWhenBothExist() throws {
        let app = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "DualLoc.app",
            bundleID: "com.example.dualloc",
            bundleName: "DualLoc",
            zhLoctableName: "网易云音乐",
            zhHantLoctableName: "網易雲音樂"
        )
        XCTAssertEqual(LocalizationReader.readSimplifiedChineseAppName(bundleURL: app), "网易云音乐")
    }

    func testReadsUTF16EncodedInfoPlistStrings() throws {
        let fm = FileManager.default
        let app = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "UTF16App.app",
            bundleID: "com.example.utf16",
            bundleName: "UTF16App"
        )
        let lproj = app.appendingPathComponent("Contents/Resources/zh_CN.lproj", isDirectory: true)
        try fm.createDirectory(at: lproj, withIntermediateDirectories: true)
        let str = "\"CFBundleDisplayName\" = \"飞书\";\n"
        let utf16Data = try XCTUnwrap(str.data(using: .utf16))
        try utf16Data.write(to: lproj.appendingPathComponent("InfoPlist.strings"))

        XCTAssertEqual(LocalizationReader.readSimplifiedChineseAppName(bundleURL: app), "飞书")
    }

    func testRecursiveScanFindsAppsUpToDepthTwo() throws {
        let fm = FileManager.default
        let depth1 = tempRoot.appendingPathComponent("JetBrains", isDirectory: true)
        let depth2 = depth1.appendingPathComponent("Suite", isDirectory: true)
        let depth3 = depth2.appendingPathComponent("TooDeep", isDirectory: true)
        try fm.createDirectory(at: depth3, withIntermediateDirectories: true)

        _ = try TestHelpers.createDummyApp(in: tempRoot, bundleFileName: "Top.app", bundleID: "com.test.top", bundleName: "顶层应用")
        _ = try TestHelpers.createDummyApp(in: depth1, bundleFileName: "Level1.app", bundleID: "com.test.l1", bundleName: "一层应用")
        _ = try TestHelpers.createDummyApp(in: depth2, bundleFileName: "Level2.app", bundleID: "com.test.l2", bundleName: "二层应用")
        _ = try TestHelpers.createDummyApp(in: depth3, bundleFileName: "Level3.app", bundleID: "com.test.l3", bundleName: "三层应用")

        let scanned = AppScanner().scan(directories: [tempRoot], maxDepth: 2)
        let ids = Set(scanned.map { $0.bundleIdentifier })
        XCTAssertTrue(ids.contains("com.test.top"))
        XCTAssertTrue(ids.contains("com.test.l1"))
        XCTAssertTrue(ids.contains("com.test.l2"))
        XCTAssertFalse(ids.contains("com.test.l3"))
    }

    func testScanDepthZeroOnlyScansDirectChildren() throws {
        let fm = FileManager.default
        let sub = tempRoot.appendingPathComponent("Subfolder", isDirectory: true)
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)

        _ = try TestHelpers.createDummyApp(in: tempRoot, bundleFileName: "Direct.app", bundleID: "com.test.direct", bundleName: "直接应用")
        _ = try TestHelpers.createDummyApp(in: sub, bundleFileName: "Nested.app", bundleID: "com.test.nested", bundleName: "嵌套应用")

        let scanned = AppScanner().scan(directories: [tempRoot], maxDepth: 0)
        XCTAssertEqual(scanned.map { $0.bundleIdentifier }, ["com.test.direct"])
    }

    func testScannerStopsAtAppBundleAndNeverIndexesInternalHelpers() throws {
        let mainApp = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "Main.app",
            bundleID: "com.test.main",
            bundleName: "主程序"
        )
        let helpersDir = mainApp.appendingPathComponent("Contents/Helpers", isDirectory: true)
        try FileManager.default.createDirectory(at: helpersDir, withIntermediateDirectories: true)
        _ = try TestHelpers.createDummyApp(
            in: helpersDir,
            bundleFileName: "InternalHelper.app",
            bundleID: "com.test.main.helper",
            bundleName: "内部辅助"
        )

        let scanned = AppScanner().scan(directories: [tempRoot], maxDepth: 4)
        XCTAssertEqual(scanned.map { $0.bundleIdentifier }, ["com.test.main"])
    }

    func testScannerSkipsFrameworksPluginsAndHiddenDirectories() throws {
        let fm = FileManager.default
        for ignored in [".hiddenDir", "SomeSDK.framework", "Audio.plugin", "Widget.appex", "Helpers"] {
            let dir = tempRoot.appendingPathComponent(ignored, isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            _ = try TestHelpers.createDummyApp(
                in: dir,
                bundleFileName: "Ignored-\(ignored).app",
                bundleID: "com.test.\(ignored)",
                bundleName: "忽略应用"
            )
        }

        let scanned = AppScanner().scan(directories: [tempRoot], maxDepth: 3)
        XCTAssertTrue(scanned.isEmpty)
    }

    func testScannerAllowsDotLocalizedOrganizerFolder() throws {
        let localizedDir = tempRoot.appendingPathComponent("Chrome Apps.localized", isDirectory: true)
        try FileManager.default.createDirectory(at: localizedDir, withIntermediateDirectories: true)
        _ = try TestHelpers.createDummyApp(
            in: localizedDir,
            bundleFileName: "WebApp.app",
            bundleID: "com.chrome.webapp",
            bundleName: "网页应用"
        )

        let scanned = AppScanner().scan(directories: [tempRoot], maxDepth: 2)
        XCTAssertEqual(scanned.map { $0.bundleIdentifier }, ["com.chrome.webapp"])
    }

    func testScannerDoesNotTraverseDirectorySymlinkCycles() throws {
        let fm = FileManager.default
        let sub = tempRoot.appendingPathComponent("FolderA", isDirectory: true)
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        let cycleLink = sub.appendingPathComponent("LoopBack")
        try fm.createSymbolicLink(at: cycleLink, withDestinationURL: tempRoot)
        _ = try TestHelpers.createDummyApp(in: sub, bundleFileName: "Valid.app", bundleID: "com.test.valid", bundleName: "正常应用")

        let scanned = AppScanner().scan(directories: [tempRoot], maxDepth: 5)
        XCTAssertEqual(scanned.count, 1)
    }

    func testScannerRejectsNonAPPLPackageTypes() throws {
        _ = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "FakeBundle.app",
            bundleID: "com.test.bndl",
            bundleName: "伪装插件",
            packageType: "BNDL"
        )
        let scanned = AppScanner().scan(directories: [tempRoot])
        XCTAssertTrue(scanned.isEmpty)
    }

    func testScannerSkipsSpotPinyinManagedProxiesAndExcludedOutputDirectory() throws {
        let outDir = tempRoot.appendingPathComponent("SpotPinyinOut", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        _ = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "LooseProxy.app",
            bundleID: "io.github.spotpinyin.proxy.com.bilibili.bilibiliPC",
            bundleName: "Bilibili"
        )
        _ = try TestHelpers.createDummyApp(
            in: outDir,
            bundleFileName: "InsideOutDir.app",
            bundleID: "com.real.insideout",
            bundleName: "输出目录内"
        )

        let scanned = AppScanner().scan(directories: [tempRoot], maxDepth: 2, excludedOutputDirectory: outDir)
        XCTAssertTrue(scanned.isEmpty)
    }

    func testScannerDeduplicatesDuplicateBundleIdentifiers() throws {
        let dir1 = tempRoot.appendingPathComponent("Dir1", isDirectory: true)
        let dir2 = tempRoot.appendingPathComponent("Dir2", isDirectory: true)
        try FileManager.default.createDirectory(at: dir1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir2, withIntermediateDirectories: true)

        _ = try TestHelpers.createDummyApp(in: dir1, bundleFileName: "抖音.app", bundleID: "com.bytedance.douyin.desktop", bundleName: "抖音")
        _ = try TestHelpers.createDummyApp(in: dir2, bundleFileName: "抖音副本.app", bundleID: "com.bytedance.douyin.desktop", bundleName: "抖音")

        let scanned = AppScanner().scan(directories: [dir1, dir2])
        XCTAssertEqual(scanned.count, 1)
    }
}
