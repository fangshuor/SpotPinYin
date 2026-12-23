import XCTest
@testable import SpotPinyinCore

final class SyncReliabilityTests: XCTestCase {
    private var tempRoot: URL!
    private var appsDir: URL!
    private var outDirA: URL!
    private var outDirB: URL!
    private var cfgDir: URL!
    private var mockLauncher: URL!

    override func setUpWithError() throws {
        tempRoot = try TestHelpers.makeTempDirectory(prefix: "SyncReliability")
        appsDir = tempRoot.appendingPathComponent("Apps", isDirectory: true)
        outDirA = tempRoot.appendingPathComponent("OutA", isDirectory: true)
        outDirB = tempRoot.appendingPathComponent("OutB", isDirectory: true)
        cfgDir = tempRoot.appendingPathComponent("Config", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        mockLauncher = try TestHelpers.makeMockLauncher(in: tempRoot)
    }

    override func tearDownWithError() throws {
        if let tempRoot = tempRoot {
            // Restore permissions on any locked test directories before removal
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: outDirA.path)
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    // Mandatory Checklist #4: Corrupted manifest must NOT silently reset state or wipe proxies
    func testCorruptedManifestThrowsAndPreservesExistingProxies() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "哔哩哔哩.app", bundleID: "com.bilibili.bilibiliPC", bundleName: "哔哩哔哩")
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let generator = ProxyGenerator(explicitLauncherURL: mockLauncher)
        let engine = SyncEngine(proxyGenerator: generator, configStore: store)
        let apps = AppScanner().scan(directories: [appsDir])
        let plans = engine.buildPlans(apps: apps, config: UserConfig())

        _ = try engine.applyPlans(plans, outputDirectory: outDirA)
        let proxyURL = outDirA.appendingPathComponent("Bilibili.app")
        XCTAssertTrue(FileManager.default.fileExists(atPath: proxyURL.path))

        // Corrupt the isolated manifest file
        let manifestURL = store.manifestFileURL(for: outDirA)
        try "{ broken json !!!".write(to: manifestURL, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(try engine.applyPlans([], outputDirectory: outDirA))
        XCTAssertTrue(FileManager.default.fileExists(atPath: proxyURL.path), "Existing proxy must remain intact when manifest is corrupted")
    }

    func testEmptyManifestFileIsDetectedAsCorrupted() throws {
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        try FileManager.default.createDirectory(at: store.manifestsDirectory, withIntermediateDirectories: true)
        try Data().write(to: store.manifestFileURL(for: outDirA))

        XCTAssertThrowsError(try store.loadManifest(outputDirectory: outDirA))
    }

    // Mandatory Checklist #5: Switching output directory never affects original directory
    func testSwitchingOutputDirectoryIsolatesManifestsAndProtectsOriginalDirectory() throws {
        let appA = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "哔哩哔哩.app", bundleID: "com.bilibili.bilibiliPC", bundleName: "哔哩哔哩")
        let appB = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "抖音.app", bundleID: "com.bytedance.douyin.desktop", bundleName: "抖音")

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let generator = ProxyGenerator(explicitLauncherURL: mockLauncher)
        let engine = SyncEngine(proxyGenerator: generator, configStore: store)

        let discA = try XCTUnwrap(AppScanner().inspectAppBundle(at: appA))
        let discB = try XCTUnwrap(AppScanner().inspectAppBundle(at: appB))

        // 1. Sync App A into outDirA
        _ = try engine.applyPlans(engine.buildPlans(apps: [discA], config: UserConfig()), outputDirectory: outDirA)
        let biliInA = outDirA.appendingPathComponent("Bilibili.app")
        XCTAssertTrue(FileManager.default.fileExists(atPath: biliInA.path))

        // 2. Sync ONLY App B into outDirB -> must NOT touch Bilibili.app in outDirA!
        _ = try engine.applyPlans(engine.buildPlans(apps: [discB], config: outDirBConfig()), outputDirectory: outDirB)
        let douyinInB = outDirB.appendingPathComponent("Douyin.app")
        XCTAssertTrue(FileManager.default.fileExists(atPath: douyinInB.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: biliInA.path))

        // 3. Uninstall outDirB -> must ONLY remove Douyin.app in outDirB, keeping Bilibili.app in outDirA!
        let uninstallB = try engine.uninstall(config: UserConfig(), outputDirectoryOverride: outDirB.path)
        XCTAssertEqual(uninstallB.removedPaths, [douyinInB.standardizedFileURL.path])
        XCTAssertFalse(FileManager.default.fileExists(atPath: douyinInB.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: biliInA.path))
    }

    private func outDirBConfig() -> UserConfig {
        UserConfig(outputDirectory: outDirB.path)
    }

    // Mandatory Checklist #6: Missing Launcher preserves existing proxies (even proxies scheduled for removal!)
    func testMissingLauncherFailsPreFlightAndPreservesExistingProxies() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "哔哩哔哩.app", bundleID: "com.bilibili.bilibiliPC", bundleName: "哔哩哔哩")
        let douyin = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "抖音.app", bundleID: "com.bytedance.douyin.desktop", bundleName: "抖音")

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let validGen = ProxyGenerator(explicitLauncherURL: mockLauncher)
        let validEngine = SyncEngine(proxyGenerator: validGen, configStore: store)

        // Initial sync with valid launcher creates Bilibili.app and Douyin.app
        let initialApps = AppScanner().scan(directories: [appsDir])
        _ = try validEngine.applyPlans(validEngine.buildPlans(apps: initialApps, config: UserConfig()), outputDirectory: outDirA)
        let biliProxy = outDirA.appendingPathComponent("Bilibili.app")
        let douyinProxy = outDirA.appendingPathComponent("Douyin.app")
        XCTAssertTrue(FileManager.default.fileExists(atPath: biliProxy.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: douyinProxy.path))

        // Remove Douyin source app AND force-rebuild Bilibili with a MISSING launcher
        try FileManager.default.removeItem(at: douyin)
        let missingLauncherURL = tempRoot.appendingPathComponent("NonExistentLauncher")
        let brokenGen = ProxyGenerator(explicitLauncherURL: missingLauncherURL)
        let brokenEngine = SyncEngine(proxyGenerator: brokenGen, configStore: store)
        let remainingApps = AppScanner().scan(directories: [appsDir])

        XCTAssertThrowsError(
            try brokenEngine.applyPlans(
                brokenEngine.buildPlans(apps: remainingApps, config: UserConfig()),
                outputDirectory: outDirA,
                force: true
            )
        )

        // Both Bilibili.app AND Douyin.app must still exist because pre-flight checked Launcher BEFORE deleting anything!
        XCTAssertTrue(FileManager.default.fileExists(atPath: biliProxy.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: douyinProxy.path))
    }

    // Mandatory Checklist #7: Code signing failure preserves existing proxy on disk untouched
    func testCodesignFailurePreservesOriginalValidProxy() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "哔哩哔哩.app", bundleID: "com.bilibili.bilibiliPC", bundleName: "哔哩哔哩")
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let validGen = ProxyGenerator(explicitLauncherURL: mockLauncher)
        let validEngine = SyncEngine(proxyGenerator: validGen, configStore: store)

        let apps = AppScanner().scan(directories: [appsDir])
        _ = try validEngine.applyPlans(validEngine.buildPlans(apps: apps, config: UserConfig()), outputDirectory: outDirA)

        let biliProxy = outDirA.appendingPathComponent("Bilibili.app")
        XCTAssertTrue(FileManager.default.fileExists(atPath: biliProxy.path))
        XCTAssertEqual(ProcessRunner.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", biliProxy.path]).exitCode, 0)

        // Attempt an update with a failing codesign binary (/usr/bin/false)
        let failingSignGen = ProxyGenerator(explicitLauncherURL: mockLauncher, codesignExecutable: "/usr/bin/false")
        let failingEngine = SyncEngine(proxyGenerator: failingSignGen, configStore: store)
        var updatedConfig = UserConfig()
        updatedConfig.appOverrides["com.bilibili.bilibiliPC"] = UserAppOverride(extraAliases: ["newalias"])

        let summary = try failingEngine.applyPlans(
            failingEngine.buildPlans(apps: apps, config: updatedConfig),
            outputDirectory: outDirA,
            force: true
        )
        XCTAssertEqual(summary.failed.count, 1)
        XCTAssertEqual(summary.updated.count, 0)

        // Original Bilibili.app must still exist AND pass strict codesign verification!
        XCTAssertTrue(FileManager.default.fileExists(atPath: biliProxy.path))
        XCTAssertEqual(ProcessRunner.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", biliProxy.path]).exitCode, 0)
    }

    // Mandatory Checklist #8: Deletion failure accurately reports Failed instead of silently claiming Removed
    func testDeletionFailureReportsErrorAndDoesNotFalselyClaimRemoved() throws {
        let biliSource = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "哔哩哔哩.app", bundleID: "com.bilibili.bilibiliPC", bundleName: "哔哩哔哩")
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let engine = SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: store)

        let apps = AppScanner().scan(directories: [appsDir])
        _ = try engine.applyPlans(engine.buildPlans(apps: apps, config: UserConfig()), outputDirectory: outDirA)
        let biliProxy = outDirA.appendingPathComponent("Bilibili.app")
        XCTAssertTrue(FileManager.default.fileExists(atPath: biliProxy.path))

        // Delete original app and make outDirA read-only (0o555) so removing Bilibili.app fails with EACCES
        try FileManager.default.removeItem(at: biliSource)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: outDirA.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: outDirA.path)
        }

        // Only test if non-root (root bypasses 0o555 permissions)
        if geteuid() != 0 {
            let cleanSummary = try engine.cleanOrphans(config: UserConfig())
            XCTAssertTrue(cleanSummary.removedPaths.isEmpty, "Must not claim removed when deletion failed")
            XCTAssertEqual(cleanSummary.failed.count, 1)
            XCTAssertTrue(FileManager.default.fileExists(atPath: biliProxy.path))
        }
    }

    // Mandatory Checklist #10: Concurrent sync processes do not corrupt each other
    func testConcurrentLockPreventsOverlappingSyncMutation() throws {
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let lockURL = store.lockFileURL(for: outDirA)

        let heldLock = AdvisoryFileLock(lockFileURL: lockURL)
        try heldLock.acquire(timeoutSeconds: 0.5)
        defer { heldLock.release() }

        let fastFailEngine = SyncEngine(
            proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher),
            configStore: store,
            lockTimeoutSeconds: 0.15
        )

        XCTAssertThrowsError(try fastFailEngine.applyPlans([], outputDirectory: outDirA)) { err in
            XCTAssertEqual(err as? FileLockError, .lockBusy(path: lockURL.path))
        }
    }

    func testLockReleasesAllowingSubsequentSyncToSucceed() throws {
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let lockURL = store.lockFileURL(for: outDirA)
        let lock = AdvisoryFileLock(lockFileURL: lockURL)
        try lock.acquire(timeoutSeconds: 0.2)
        lock.release()

        let engine = SyncEngine(
            proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher),
            configStore: store,
            lockTimeoutSeconds: 0.2
        )
        let summary = try engine.applyPlans([], outputDirectory: outDirA)
        XCTAssertFalse(summary.hasFailures)
    }

    func testIncrementalSyncLeavesUnchangedProxiesUntouched() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "抖音.app", bundleID: "com.bytedance.douyin.desktop", bundleName: "抖音")
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let engine = SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: store)
        let plans = engine.buildPlans(apps: AppScanner().scan(directories: [appsDir]), config: UserConfig())

        let first = try engine.applyPlans(plans, outputDirectory: outDirA)
        XCTAssertEqual(first.created.count, 1)
        XCTAssertEqual(first.unchanged.count, 0)

        let second = try engine.applyPlans(plans, outputDirectory: outDirA)
        XCTAssertEqual(second.created.count, 0)
        XCTAssertEqual(second.updated.count, 0)
        XCTAssertEqual(second.unchanged.count, 1)
    }

    func testRenamingStyleCleansUpPreviousProxyBundleNameAfterGeneratingNew() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "WeChat.app", bundleID: "com.tencent.xinWeChat", bundleName: "WeChat", zhStringsName: "微信")
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let engine = SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: store)
        let apps = AppScanner().scan(directories: [appsDir])

        // Style .auto -> "微信.app"
        _ = try engine.applyPlans(engine.buildPlans(apps: apps, config: UserConfig(), namingStyleOverride: .auto), outputDirectory: outDirA)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDirA.appendingPathComponent("微信.app").path))

        // Switch style to .pinyin -> "Weixin.app", removing old "微信.app"
        let res = try engine.applyPlans(engine.buildPlans(apps: apps, config: UserConfig(), namingStyleOverride: .pinyin), outputDirectory: outDirA)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDirA.appendingPathComponent("Weixin.app").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: outDirA.appendingPathComponent("微信.app").path))
        XCTAssertEqual(res.removedPaths.count, 1)
    }

    func testSmartZeroDuplicateNamingExcludesOriginalIndexedTitle() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "哔哩哔哩.app", bundleID: "com.bilibili.bilibiliPC", bundleName: "哔哩哔哩")
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "WeChat.app", bundleID: "com.tencent.xinWeChat", bundleName: "WeChat", zhStringsName: "微信")

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let engine = SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: store)
        let plans = engine.buildPlans(apps: AppScanner().scan(directories: [appsDir]), config: UserConfig())

        let bili = try XCTUnwrap(plans.first { $0.app.bundleIdentifier == "com.bilibili.bilibiliPC" })
        XCTAssertEqual(bili.proxyBundleName, "Bilibili")
        XCTAssertFalse(bili.alternateNames.contains("哔哩哔哩"))

        let wx = try XCTUnwrap(plans.first { $0.app.bundleIdentifier == "com.tencent.xinWeChat" })
        XCTAssertEqual(wx.proxyBundleName, "微信")
        XCTAssertFalse(wx.alternateNames.map { $0.lowercased() }.contains("wechat"))
    }

    func testCaseInsensitiveFilenameCollisionIsDisambiguated() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "Dictionary.app", bundleID: "com.apple.Dictionary", bundleName: "Dictionary", zhLoctableName: "词典")
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "YoudaoDict.app", bundleID: "com.youdao.dict", bundleName: "YoudaoDict", zhLoctableName: "词典")

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let engine = SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: store)
        let plans = engine.buildPlans(apps: AppScanner().scan(directories: [appsDir]), config: UserConfig())

        XCTAssertEqual(plans.count, 2)
        XCTAssertNotEqual(plans[0].proxyBundleName.lowercased(), plans[1].proxyBundleName.lowercased())
    }

    // P1.3: `prefer` alias collision control
    func testPreferredAliasOwnerExcludesAliasFromCompetingProxies() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "Books.app", bundleID: "com.apple.iBooksX", bundleName: "Books", zhLoctableName: "图书")
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "Tips.app", bundleID: "com.apple.tips", bundleName: "Tips", zhLoctableName: "提示")

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let engine = SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: store)
        let apps = AppScanner().scan(directories: [appsDir])

        // Without preference, both have "ts"
        let defaultPlans = engine.buildPlans(apps: apps, config: UserConfig())
        XCTAssertTrue(defaultPlans.allSatisfy { $0.alternateNames.contains("ts") })

        // Prefer "ts" -> 图书
        var preferredConfig = UserConfig()
        preferredConfig.preferredAliasOwners["ts"] = "图书"
        let resolvedPlans = engine.buildPlans(apps: apps, config: preferredConfig)

        let booksPlan = try XCTUnwrap(resolvedPlans.first { $0.app.bundleIdentifier == "com.apple.iBooksX" })
        let tipsPlan = try XCTUnwrap(resolvedPlans.first { $0.app.bundleIdentifier == "com.apple.tips" })
        XCTAssertTrue(booksPlan.alternateNames.contains("ts"))
        XCTAssertFalse(tipsPlan.alternateNames.contains("ts"))
        XCTAssertFalse(tipsPlan.alternateNames.contains("t s"))
        preferredConfig.preferredAliasOwners["ts"] = "com.apple.iBooksX"
        XCTAssertEqual(engine.buildPlans(apps: apps, config: preferredConfig), resolvedPlans)
        preferredConfig.preferredAliasOwners["ts"] = "missing-app"
        XCTAssertTrue(engine.buildPlans(apps: apps, config: preferredConfig).allSatisfy { $0.alternateNames.contains("ts") })
        // Tips still keeps its full pinyin "tishi"!
        XCTAssertTrue(tipsPlan.alternateNames.contains("tishi"))
    }

    // P1.1: Per-app English IME bridge control
    func testPerAppEnglishIMEEnableOnlyCreatesBridgeForSelectedApp() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "Cursor.app", bundleID: "com.todesktop.cursor", bundleName: "Cursor")
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "Telegram.app", bundleID: "ru.keepcoder.Telegram", bundleName: "Telegram")

        var config = UserConfig(includeEnglishIMEApps: false)
        config.appOverrides["com.todesktop.cursor"] = UserAppOverride(enableEnglishIME: true)

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let engine = SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: store)
        let plans = engine.buildPlans(apps: AppScanner().scan(directories: [appsDir]), config: config)

        XCTAssertEqual(plans.map { $0.app.bundleIdentifier }, ["com.todesktop.cursor"])
        XCTAssertTrue(plans[0].isEnglishIMEBridgeOnly)
    }

    func testPerAppEnglishIMEDisableOverridesGlobalEnable() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "Cursor.app", bundleID: "com.todesktop.cursor", bundleName: "Cursor")
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "Telegram.app", bundleID: "ru.keepcoder.Telegram", bundleName: "Telegram")

        var config = UserConfig(includeEnglishIMEApps: true)
        config.appOverrides["ru.keepcoder.Telegram"] = UserAppOverride(enableEnglishIME: false)

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let engine = SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: store)
        let plans = engine.buildPlans(apps: AppScanner().scan(directories: [appsDir]), config: config)

        XCTAssertEqual(plans.map { $0.app.bundleIdentifier }, ["com.todesktop.cursor"])
    }

    func testSyncSummaryReportsDuplicateDisplayNamesWhenEnglishIMEEnabled() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "Cursor.app", bundleID: "com.todesktop.cursor", bundleName: "Cursor")
        let config = UserConfig(includeEnglishIMEApps: true)
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let engine = SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: store)
        let plans = engine.buildPlans(apps: AppScanner().scan(directories: [appsDir]), config: config)

        let summary = try engine.applyPlans(plans, outputDirectory: outDirA, dryRun: true)
        XCTAssertEqual(summary.duplicateDisplayNames, ["Cursor"])
    }

    func testCustomUserAliasCreatesProxyForPureEnglishAppEvenWithoutGlobalEnglishIME() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "CapCut.app", bundleID: "com.lemon.lvoverseas", bundleName: "CapCut")
        var config = UserConfig(includeEnglishIMEApps: false)
        config.appOverrides["com.lemon.lvoverseas"] = UserAppOverride(extraAliases: ["jianying", "jy", "剪映"])

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA)
        let engine = SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: store)
        let plans = engine.buildPlans(apps: AppScanner().scan(directories: [appsDir]), config: config)

        XCTAssertEqual(plans.count, 1)
        XCTAssertEqual(plans[0].proxyBundleName, "剪映")
        XCTAssertTrue(plans[0].alternateNames.contains("jianying"))
    }
}

extension SyncReliabilityTests {
    private var isolatedStore: ConfigStore { ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDirA) }

    private func makePlans(id: String = "test.first", style: ProxyNamingStyle = .auto) throws -> [AppAliasPlan] {
        let url = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: id + ".app",
                                                 bundleID: id, bundleName: "Sample", zhLoctableName: "抖音")
        let app = try XCTUnwrap(AppScanner().inspectAppBundle(at: url))
        return SyncEngine().buildPlans(apps: [app], config: UserConfig(), namingStyleOverride: style)
    }

    private var isolatedEngine: SyncEngine {
        SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: isolatedStore)
    }

    func testPreviewCreatesNeitherLockNorState() throws {
        _ = try isolatedEngine.applyPlans(try makePlans(), outputDirectory: outDirA, dryRun: true)
        _ = try isolatedEngine.cleanOrphans(config: UserConfig(), dryRun: true)
        _ = try isolatedEngine.uninstall(config: UserConfig(), purgeConfig: true, dryRun: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cfgDir.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: outDirA.path))
    }

    func testRenameSigningFailureKeepsOldName() throws {
        let plans = try makePlans()
        _ = try isolatedEngine.applyPlans(plans, outputDirectory: outDirA)
        let renamed = isolatedEngine.buildPlans(apps: plans.map(\.app), config: UserConfig(), namingStyleOverride: .pinyin)
        XCTAssertNotEqual(plans.first?.proxyBundleName, renamed.first?.proxyBundleName)
        let bad = ProxyGenerator(explicitLauncherURL: mockLauncher, codesignExecutable: "/usr/bin/false")
        let result = try SyncEngine(proxyGenerator: bad, configStore: isolatedStore).applyPlans(renamed, outputDirectory: outDirA)
        XCTAssertTrue(result.hasFailures)
        XCTAssertTrue(result.removedPaths.isEmpty)
        XCTAssertTrue(ProxyGenerator.isSpotPinyinManagedBundle(at: outDirA.appendingPathComponent("抖音.app")))
    }

    func testReboundNameSurvivesObsoleteRecordCleanup() throws {
        _ = try isolatedEngine.applyPlans(try makePlans(), outputDirectory: outDirA)
        let result = try isolatedEngine.applyPlans(try makePlans(id: "test.second"), outputDirectory: outDirA)
        XCTAssertFalse(result.hasFailures)
        XCTAssertEqual(ProxyGenerator.inspectBundle(at: outDirA.appendingPathComponent("抖音.app")).targetBundleIdentifier, "test.second")
        XCTAssertEqual(Set(try isolatedStore.loadManifest(outputDirectory: outDirA).proxies.keys), ["test.second"])
    }

    func testMissingLauncherTriggersIncrementalRepair() throws {
        let plans = try makePlans()
        _ = try isolatedEngine.applyPlans(plans, outputDirectory: outDirA)
        let launcher = outDirA.appendingPathComponent("抖音.app/Contents/MacOS/SpotPinyinLauncher")
        try FileManager.default.removeItem(at: launcher)
        XCTAssertEqual(try isolatedEngine.applyPlans(plans, outputDirectory: outDirA).updated.count, 1)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: launcher.path))
    }

    func testPurgePreservesOtherManifestsAndPersonalFiles() throws {
        try isolatedStore.saveConfig(UserConfig())
        let note = cfgDir.appendingPathComponent("notes.txt")
        try Data("keep".utf8).write(to: note)
        _ = try isolatedEngine.applyPlans(try makePlans(), outputDirectory: outDirB)
        _ = try isolatedEngine.uninstall(config: UserConfig(), purgeConfig: true)
        XCTAssertEqual(try isolatedStore.loadManifest(outputDirectory: outDirB).proxies.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: note.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: isolatedStore.configFileURL.path))
    }

    func testMismatchedManifestIsRejected() throws {
        try isolatedStore.saveManifest(SyncManifest(outputDirectory: outDirB.path), for: outDirA)
        XCTAssertThrowsError(try isolatedStore.loadManifest(outputDirectory: outDirA))
    }

    func testRejectsAmbiguousOutputAndNestedApp() {
        XCTAssertThrowsError(try CLIParser.parse(["uninstall", "--output-dir", "  "]))
        XCTAssertThrowsError(try CLIParser.parse(["sync", "--output-dir=a", "--output-dir", "b"]))
        XCTAssertThrowsError(try ConfigStore.validateSafeOutputDirectory(appsDir.appendingPathComponent("Some.app/Contents")))
    }

    func testProcessDrainsLargeOutput() {
        let result = ProcessRunner.run("/usr/bin/head", ["-c", "524288", "/dev/zero"])
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.output.utf8.count, 524288)
    }

    func testRejectsSymlinkAboveOutputDirectory() throws {
        let link = tempRoot.appendingPathComponent("redirect")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: appsDir)
        XCTAssertThrowsError(try ConfigStore.validateSafeOutputDirectory(link.appendingPathComponent("Nested")))
    }

    func testDuplicatePlanDoesNotCrashOrMutate() throws {
        let plans = try makePlans()
        XCTAssertThrowsError(try isolatedEngine.applyPlans(plans + plans, outputDirectory: outDirA))
        XCTAssertFalse(FileManager.default.fileExists(atPath: outDirA.path))
    }
}
