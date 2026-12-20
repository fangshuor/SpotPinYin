import XCTest
@testable import SpotPinyinCore

final class FileSafetyTests: XCTestCase {
    private var tempRoot: URL!
    private var appsDir: URL!
    private var outDir: URL!
    private var cfgDir: URL!
    private var mockLauncher: URL!

    override func setUpWithError() throws {
        tempRoot = try TestHelpers.makeTempDirectory(prefix: "FileSafetyTests")
        appsDir = tempRoot.appendingPathComponent("Apps", isDirectory: true)
        outDir = tempRoot.appendingPathComponent("ManagedProxies", isDirectory: true)
        cfgDir = tempRoot.appendingPathComponent("Config", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        mockLauncher = try TestHelpers.makeMockLauncher(in: tempRoot)
    }

    override func tearDownWithError() throws {
        if let tempRoot = tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    // Mandatory Checklist #1: Never overwrite an unmanaged real app in output directory
    func testProxyGeneratorRefusesToOverwriteRealUnmanagedApp() throws {
        let realAppInOut = try TestHelpers.createDummyApp(
            in: outDir,
            bundleFileName: "Bilibili.app",
            bundleID: "com.user.real.bilibili",
            bundleName: "Bilibili"
        )
        let markerFile = realAppInOut.appendingPathComponent("Contents/USER_REAL_DATA.txt")
        try "precious user file".write(to: markerFile, atomically: true, encoding: .utf8)

        let sourceApp = try TestHelpers.createDummyApp(
            in: appsDir,
            bundleFileName: "哔哩哔哩.app",
            bundleID: "com.bilibili.bilibiliPC",
            bundleName: "哔哩哔哩"
        )
        let discovered = try XCTUnwrap(AppScanner().inspectAppBundle(at: sourceApp))
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir)
        let generator = ProxyGenerator(explicitLauncherURL: mockLauncher)
        let engine = SyncEngine(proxyGenerator: generator, configStore: store)
        let plan = try XCTUnwrap(engine.buildPlans(apps: [discovered], config: UserConfig()).first)

        XCTAssertThrowsError(try generator.generateProxyBundle(plan: plan, in: outDir, launcherURL: mockLauncher)) { err in
            XCTAssertEqual(err as? ProxyGeneratorError, .unmanagedBundleConflict(path: realAppInOut.standardizedFileURL.path))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: markerFile.path))
    }

    func testSyncWithForceStillRefusesToOverwriteRealUnmanagedApp() throws {
        let realAppInOut = try TestHelpers.createDummyApp(
            in: outDir,
            bundleFileName: "Bilibili.app",
            bundleID: "com.user.real.bilibili",
            bundleName: "Bilibili"
        )
        let markerFile = realAppInOut.appendingPathComponent("Contents/PRECIOUS.txt")
        try "do not touch".write(to: markerFile, atomically: true, encoding: .utf8)

        _ = try TestHelpers.createDummyApp(
            in: appsDir,
            bundleFileName: "哔哩哔哩.app",
            bundleID: "com.bilibili.bilibiliPC",
            bundleName: "哔哩哔哩"
        )

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir)
        let generator = ProxyGenerator(explicitLauncherURL: mockLauncher)
        let engine = SyncEngine(proxyGenerator: generator, configStore: store)
        let apps = AppScanner().scan(directories: [appsDir], excludedOutputDirectory: outDir)
        let plans = engine.buildPlans(apps: apps, config: UserConfig())

        let summary = try engine.applyPlans(plans, outputDirectory: outDir, dryRun: false, force: true)
        XCTAssertEqual(summary.failed.count, 1)
        XCTAssertEqual(summary.created.count, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: markerFile.path))
    }

    func testUninstallNeverDeletesRealUnmanagedAppsInsideOutputDirectory() throws {
        let realApp = try TestHelpers.createDummyApp(
            in: outDir,
            bundleFileName: "RealUserTool.app",
            bundleID: "com.user.tool",
            bundleName: "RealUserTool"
        )
        _ = try TestHelpers.createDummyApp(
            in: appsDir,
            bundleFileName: "抖音.app",
            bundleID: "com.bytedance.douyin.desktop",
            bundleName: "抖音"
        )

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir)
        let generator = ProxyGenerator(explicitLauncherURL: mockLauncher)
        let engine = SyncEngine(proxyGenerator: generator, configStore: store)
        let plans = engine.buildPlans(apps: AppScanner().scan(directories: [appsDir]), config: UserConfig())
        _ = try engine.applyPlans(plans, outputDirectory: outDir)

        let douyinProxy = outDir.appendingPathComponent("Douyin.app")
        XCTAssertTrue(FileManager.default.fileExists(atPath: douyinProxy.path))

        let uninstallSummary = try engine.uninstall(config: UserConfig())
        XCTAssertEqual(uninstallSummary.removedPaths, [douyinProxy.standardizedFileURL.path])
        XCTAssertTrue(FileManager.default.fileExists(atPath: realApp.path))
    }

    func testCleanOrphansNeverDeletesRealUnmanagedApps() throws {
        let realApp = try TestHelpers.createDummyApp(
            in: outDir,
            bundleFileName: "MyApp.app",
            bundleID: "com.user.myapp",
            bundleName: "MyApp",
            extraPlistEntries: ["SpotPinyinTargetPath": "/nonexistent/missing.app"]
        )

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir)
        let engine = SyncEngine(proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher), configStore: store)
        let cleanSummary = try engine.cleanOrphans(config: UserConfig())
        XCTAssertTrue(cleanSummary.removedPaths.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: realApp.path))
    }

    func testBundleWithManagedFlagButWrongBundleIDPrefixIsRejectedAsUnmanaged() throws {
        let spoofed = try TestHelpers.createDummyApp(
            in: outDir,
            bundleFileName: "Spoofed.app",
            bundleID: "com.real.company.app",
            bundleName: "Spoofed",
            extraPlistEntries: ["SpotPinyinManaged": true]
        )
        XCTAssertFalse(ProxyGenerator.isSpotPinyinManagedBundle(at: spoofed))
    }

    func testBundleWithProxyPrefixButMissingManagedFlagIsRejectedAsUnmanaged() throws {
        let partial = try TestHelpers.createDummyApp(
            in: outDir,
            bundleFileName: "Partial.app",
            bundleID: "io.github.spotpinyin.proxy.com.example",
            bundleName: "Partial"
        )
        XCTAssertFalse(ProxyGenerator.isSpotPinyinManagedBundle(at: partial))
    }

    func testSymlinkAtProxyDestinationIsNeverFollowedOrOverwritten() throws {
        let protectedTarget = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "ProtectedOriginal.app",
            bundleID: "io.github.spotpinyin.proxy.com.bilibili.bilibiliPC",
            bundleName: "Protected",
            extraPlistEntries: ["SpotPinyinManaged": true]
        )
        let symlinkInOut = outDir.appendingPathComponent("Bilibili.app")
        try FileManager.default.createSymbolicLink(at: symlinkInOut, withDestinationURL: protectedTarget)

        let sourceApp = try TestHelpers.createDummyApp(
            in: appsDir,
            bundleFileName: "哔哩哔哩.app",
            bundleID: "com.bilibili.bilibiliPC",
            bundleName: "哔哩哔哩"
        )
        let discovered = try XCTUnwrap(AppScanner().inspectAppBundle(at: sourceApp))
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir)
        let generator = ProxyGenerator(explicitLauncherURL: mockLauncher)
        let engine = SyncEngine(proxyGenerator: generator, configStore: store)
        let plan = try XCTUnwrap(engine.buildPlans(apps: [discovered], config: UserConfig()).first)

        XCTAssertThrowsError(try generator.generateProxyBundle(plan: plan, in: outDir, launcherURL: mockLauncher)) { err in
            XCTAssertEqual(err as? ProxyGeneratorError, .symlinkConflict(path: symlinkInOut.standardizedFileURL.path))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: protectedTarget.path))
    }

    func testSymlinkInsideBundleContentsIsRejectedByInspectBundle() throws {
        let fakeBundle = outDir.appendingPathComponent("EvilContentsLink.app", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeBundle, withIntermediateDirectories: true)
        let targetContents = tempRoot.appendingPathComponent("FakeContents", isDirectory: true)
        try FileManager.default.createDirectory(at: targetContents, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: fakeBundle.appendingPathComponent("Contents"),
            withDestinationURL: targetContents
        )
        XCTAssertFalse(ProxyGenerator.isSpotPinyinManagedBundle(at: fakeBundle))
    }

    func testTargetMismatchOnExistingManagedProxyThrowsUnlessRebindAllowed() throws {
        let appA = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "甲应用.app", bundleID: "com.test.a", bundleName: "甲应用")
        let appB = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "乙应用.app", bundleID: "com.test.b", bundleName: "乙应用")

        let discA = try XCTUnwrap(AppScanner().inspectAppBundle(at: appA))
        let discB = try XCTUnwrap(AppScanner().inspectAppBundle(at: appB))

        let generator = ProxyGenerator(explicitLauncherURL: mockLauncher)
        let planA = AppAliasPlan(
            app: discA, chineseName: "甲应用", proxyBundleName: "SharedName",
            proxyBundleIdentifier: "io.github.spotpinyin.proxy.com.test.a",
            fullPinyin: "jiayingyong", initials: "jyy", alternateNames: ["jiayingyong"],
            userAliases: [], fingerprint: "fpA"
        )
        let planB = AppAliasPlan(
            app: discB, chineseName: "乙应用", proxyBundleName: "SharedName",
            proxyBundleIdentifier: "io.github.spotpinyin.proxy.com.test.b",
            fullPinyin: "yiyingyong", initials: "yyy", alternateNames: ["yiyingyong"],
            userAliases: [], fingerprint: "fpB"
        )

        _ = try generator.generateProxyBundle(plan: planA, in: outDir, launcherURL: mockLauncher)
        XCTAssertThrowsError(
            try generator.generateProxyBundle(plan: planB, in: outDir, launcherURL: mockLauncher, allowManagedTargetRebind: false)
        )
    }

    // Unsafe output directory validations
    func testRejectsRootDirectoryAsOutputDirectory() {
        XCTAssertThrowsError(try ConfigStore.validateSafeOutputDirectory(URL(fileURLWithPath: "/")))
    }

    func testRejectsSystemApplicationsAsOutputDirectory() {
        XCTAssertThrowsError(try ConfigStore.validateSafeOutputDirectory(URL(fileURLWithPath: "/Applications")))
        XCTAssertThrowsError(try ConfigStore.validateSafeOutputDirectory(URL(fileURLWithPath: "/System/Applications")))
    }

    func testRejectsUserHomeAndRootHomeApplicationsAsOutputDirectory() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        XCTAssertThrowsError(try ConfigStore.validateSafeOutputDirectory(home))
        XCTAssertThrowsError(try ConfigStore.validateSafeOutputDirectory(home.appendingPathComponent("Applications")))
        XCTAssertThrowsError(try ConfigStore.validateSafeOutputDirectory(home.appendingPathComponent("Desktop")))
        XCTAssertThrowsError(try ConfigStore.validateSafeOutputDirectory(home.appendingPathComponent("Documents")))
        XCTAssertThrowsError(try ConfigStore.validateSafeOutputDirectory(home.appendingPathComponent("Downloads")))
    }

    func testRejectsSymbolicLinkAsOutputDirectory() throws {
        let realDir = tempRoot.appendingPathComponent("RealDir", isDirectory: true)
        try FileManager.default.createDirectory(at: realDir, withIntermediateDirectories: true)
        let linkDir = tempRoot.appendingPathComponent("SymlinkOut")
        try FileManager.default.createSymbolicLink(at: linkDir, withDestinationURL: realDir)

        XCTAssertThrowsError(try ConfigStore.validateSafeOutputDirectory(linkDir))
    }

    func testAllowsDedicatedSubfolderInsideHomeApplications() {
        let safe = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/SpotPinyin")
        XCTAssertNoThrow(try ConfigStore.validateSafeOutputDirectory(safe))
    }

    func testSanitizeFilenameStripsPathTraversalAndLeadingDots() {
        let sanitized = StringHelpers.sanitizeFilename("../../.hidden/Evil:App*Name")
        XCTAssertFalse(sanitized.contains("/"))
        XCTAssertFalse(sanitized.hasPrefix("."))
    }

    func testPathTraversalInPlanProxyBundleNameIsRejected() throws {
        let sourceApp = try TestHelpers.createDummyApp(
            in: appsDir,
            bundleFileName: "抖音.app",
            bundleID: "com.bytedance.douyin.desktop",
            bundleName: "抖音"
        )
        let disc = try XCTUnwrap(AppScanner().inspectAppBundle(at: sourceApp))
        let maliciousPlan = AppAliasPlan(
            app: disc,
            chineseName: "抖音",
            proxyBundleName: "../EscapedBundle",
            proxyBundleIdentifier: "io.github.spotpinyin.proxy.com.bytedance.douyin.desktop",
            fullPinyin: "douyin",
            initials: "dy",
            alternateNames: ["douyin"],
            userAliases: [],
            fingerprint: "evil"
        )
        let generator = ProxyGenerator(explicitLauncherURL: mockLauncher)
        XCTAssertThrowsError(try generator.generateProxyBundle(plan: maliciousPlan, in: outDir, launcherURL: mockLauncher))
    }
}
