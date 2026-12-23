import AppKit
import CoreServices
import XCTest
@testable import SpotPinyinCore

final class LauncherAndConfigTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = try TestHelpers.makeTempDirectory(prefix: "LauncherConfigTests")
    }

    override func tearDownWithError() throws {
        if let tempRoot = tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    private func locateRealLauncherBinary() throws -> URL {
        // Locate the real compiled SpotPinyinLauncher binary produced by SwiftPM
        return try ProxyGenerator().locateLauncherExecutable()
    }

    private func writeProxyPlist(targetBundleID: String?, targetPath: String?) throws -> URL {
        var dict: [String: Any] = [
            "CFBundleIdentifier": "io.github.spotpinyin.proxy.test",
            "SpotPinyinManaged": true
        ]
        if let bid = targetBundleID {
            dict["SpotPinyinTargetBundleID"] = bid
        }
        if let path = targetPath {
            dict["SpotPinyinTargetPath"] = path
        }
        let plistURL = tempRoot.appendingPathComponent("TestProxy-\(UUID().uuidString).plist")
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: plistURL)
        return plistURL
    }

    // MARK: - Real SpotPinyinLauncher Binary Tests (1-8)

    func testRealLauncherResolvesExistingVerifiedTargetPath() throws {
        let launcher = try locateRealLauncherBinary()
        let app = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "TargetA.app",
            bundleID: "com.spotpinyin.test.targetA",
            bundleName: "TargetA"
        )
        let plist = try writeProxyPlist(targetBundleID: "com.spotpinyin.test.targetA", targetPath: app.path)

        let res = ProcessRunner.run(launcher.path, ["--resolve-only", "--plist", plist.path])
        XCTAssertEqual(res.exitCode, 0, "stderr/out: \(res.output)")
        XCTAssertEqual(res.output.trimmingCharacters(in: .whitespacesAndNewlines), app.path)
    }

    func testRealLauncherPrefersVerifiedRecordedPathOverOtherCopiesWithSameBundleID() throws {
        let launcher = try locateRealLauncherBinary()
        let dir1 = tempRoot.appendingPathComponent("Primary", isDirectory: true)
        let dir2 = tempRoot.appendingPathComponent("Backup", isDirectory: true)
        try FileManager.default.createDirectory(at: dir1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir2, withIntermediateDirectories: true)

        let sharedBID = "com.apple.Calculator"
        let customCopy = try TestHelpers.createDummyApp(
            in: dir2,
            bundleFileName: "Calculator.app",
            bundleID: sharedBID,
            bundleName: "Calculator"
        )
        let plist = try writeProxyPlist(targetBundleID: sharedBID, targetPath: customCopy.path)

        let res = ProcessRunner.run(launcher.path, ["--resolve-only", "--plist", plist.path])
        XCTAssertEqual(res.exitCode, 0)
        // Must prefer the recorded valid path `customCopy.path` rather than `/System/Applications/Calculator.app`!
        XCTAssertEqual(res.output.trimmingCharacters(in: .whitespacesAndNewlines), customCopy.path)
    }

    // Mandatory Checklist #9: When original app moves, Launcher still resolves it via Bundle ID
    func testRealLauncherFallsBackToBundleIdentifierWhenOriginalAppMoved() throws {
        let launcher = try locateRealLauncherBinary()
        // Simulate an app that used to be at /nonexistent/MovedCalculator.app, while com.apple.Calculator exists on macOS
        let stalePath = tempRoot.appendingPathComponent("OldLocation/Calculator.app").path
        let plist = try writeProxyPlist(targetBundleID: "com.apple.Calculator", targetPath: stalePath)

        let res = ProcessRunner.run(launcher.path, ["--resolve-only", "--plist", plist.path])
        if FileManager.default.fileExists(atPath: "/System/Applications/Calculator.app") {
            XCTAssertEqual(res.exitCode, 0)
            XCTAssertTrue(res.output.contains("Calculator.app"), "Expected fallback resolution via NSWorkspace Bundle ID, got: \(res.output)")
        }
    }

    func testRealLauncherRejectsRecordedPathIfBundleIDMismatchesAndFallsBack() throws {
        let launcher = try locateRealLauncherBinary()
        // Recorded path now points to a DIFFERENT app (wrong bundle ID)!
        let wrongApp = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "WrongApp.app",
            bundleID: "com.completely.different.app",
            bundleName: "WrongApp"
        )
        let plist = try writeProxyPlist(targetBundleID: "com.nonexistent.uninstalled.\(UUID().uuidString)", targetPath: wrongApp.path)

        let res = ProcessRunner.run(launcher.path, ["--resolve-only", "--plist", plist.path])
        XCTAssertEqual(res.exitCode, 66, "Must not launch WrongApp when its CFBundleIdentifier does not match SpotPinyinTargetBundleID")
    }

    func testRealLauncherReturnsTargetNotFoundExitCode66WhenAppUninstalled() throws {
        let launcher = try locateRealLauncherBinary()
        let plist = try writeProxyPlist(
            targetBundleID: "com.nonexistent.missing.\(UUID().uuidString)",
            targetPath: tempRoot.appendingPathComponent("Deleted.app").path
        )

        let res = ProcessRunner.run(launcher.path, ["--no-alert", "--plist", plist.path])
        XCTAssertEqual(res.exitCode, 66)
        XCTAssertTrue(res.output.contains("could not be found"))
    }

    func testRealLauncherReturnsExitCode64OnUnknownArgument() throws {
        let launcher = try locateRealLauncherBinary()
        let res = ProcessRunner.run(launcher.path, ["--bogus-flag"])
        XCTAssertEqual(res.exitCode, 64)
    }

    func testRealLauncherIgnoresLaunchServicesPSNArgument() throws {
        let launcher = try locateRealLauncherBinary()
        let app = try TestHelpers.createDummyApp(
            in: tempRoot,
            bundleFileName: "PSNTarget.app",
            bundleID: "com.spotpinyin.psntest",
            bundleName: "PSNTarget"
        )
        let plist = try writeProxyPlist(targetBundleID: "com.spotpinyin.psntest", targetPath: app.path)

        let res = ProcessRunner.run(launcher.path, ["-psn_0_123456", "--resolve-only", "--plist", plist.path])
        XCTAssertEqual(res.exitCode, 0)
    }

    func testRealLauncherEndToEndOpenApplicationOfBenignBackgroundStubApp() throws {
        let launcher = try locateRealLauncherBinary()
        let fm = FileManager.default

        // Build a tiny real Mach-O LSUIElement target app that writes a marker file and exits immediately
        let targetApp = tempRoot.appendingPathComponent("StubTarget.app", isDirectory: true)
        let macosDir = targetApp.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: macosDir, withIntermediateDirectories: true)

        let src = tempRoot.appendingPathComponent("stub_target.c")
        let marker = tempRoot.appendingPathComponent("started")
        let source = """
        #include <stdio.h>
        int main(void) {
            FILE *f = fopen("\(marker.path)", "w");
            if (!f) return 1;
            return fclose(f);
        }
        """
        try source.write(to: src, atomically: true, encoding: .utf8)
        let execPath = macosDir.appendingPathComponent("StubTarget").path
        let clangRes = ProcessRunner.run("/usr/bin/clang", [src.path, "-o", execPath])
        try XCTSkipIf(clangRes.exitCode != 0 && !fm.fileExists(atPath: "/usr/bin/clang"), "Missing clang")
        XCTAssertEqual(clangRes.exitCode, 0, clangRes.output)

        let targetPlist: [String: Any] = [
            "CFBundleIdentifier": "io.spotpinyin.test.stubtarget.\(UUID().uuidString.prefix(8))",
            "CFBundleName": "StubTarget",
            "CFBundleExecutable": "StubTarget",
            "CFBundlePackageType": "APPL",
            "LSUIElement": true
        ]
        try PropertyListSerialization.data(fromPropertyList: targetPlist, format: .xml, options: 0)
            .write(to: targetApp.appendingPathComponent("Contents/Info.plist"))
        XCTAssertEqual(ProcessRunner.run("/usr/bin/codesign", ["--force", "--sign", "-", targetApp.path]).exitCode, 0)

        let proxyPlist = try writeProxyPlist(
            targetBundleID: targetPlist["CFBundleIdentifier"] as? String,
            targetPath: targetApp.path
        )

        let t0 = Date()
        let launchRes = ProcessRunner.run(launcher.path, ["--no-alert", "--timeout", "4.0", "--plist", proxyPlist.path])
        let elapsedMs = Date().timeIntervalSince(t0) * 1000.0
        if launchRes.exitCode == 1 && NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.calculator") == nil {
            throw XCTSkip("LaunchServices unavailable: " + launchRes.output)
        }
        XCTAssertEqual(launchRes.exitCode, 0, launchRes.output)
        let deadline = Date().addingTimeInterval(2)
        while !fm.fileExists(atPath: marker.path) && Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
        XCTAssertTrue(fm.fileExists(atPath: marker.path), "The target must actually run")
        XCTAssertLessThan(elapsedMs, 4000.0)
    }

    // MARK: - Config Compatibility & Migration Tests (9-16)

    func testDecodesLegacyV1ConfigJSONWithoutNewFields() throws {
        let cfgDir = tempRoot.appendingPathComponent("V1Cfg", isDirectory: true)
        try FileManager.default.createDirectory(at: cfgDir, withIntermediateDirectories: true)
        let v1JSON = """
        {
          "version": 1,
          "includeSystemApps": false,
          "namingStyle": "pinyin",
          "additionalScanDirectories": [],
          "appOverrides": {
            "com.bilibili.bilibiliPC": {
              "extraAliases": ["bili2"],
              "excluded": false
            }
          }
        }
        """
        try v1JSON.write(to: cfgDir.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)

        let store = ConfigStore(configDirectory: cfgDir)
        let loaded = try store.loadConfig()
        XCTAssertFalse(loaded.includeSystemApps)
        XCTAssertFalse(loaded.includeEnglishIMEApps)
        XCTAssertEqual(loaded.namingStyle, .pinyin)
        XCTAssertEqual(loaded.maxScanDepth, 2)
        XCTAssertTrue(loaded.preferredAliasOwners.isEmpty)
        XCTAssertEqual(loaded.appOverrides["com.bilibili.bilibiliPC"]?.extraAliases, ["bili2"])
        XCTAssertNil(loaded.appOverrides["com.bilibili.bilibiliPC"]?.enableEnglishIME)
    }

    func testCorruptedConfigFileThrowsInsteadOfSilentlyResetting() throws {
        let cfgDir = tempRoot.appendingPathComponent("BadCfg", isDirectory: true)
        try FileManager.default.createDirectory(at: cfgDir, withIntermediateDirectories: true)
        try "{ not valid json".write(to: cfgDir.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)

        let store = ConfigStore(configDirectory: cfgDir)
        XCTAssertThrowsError(try store.loadConfig())
    }

    func testEmptyConfigFileThrowsInsteadOfSilentlyResetting() throws {
        let cfgDir = tempRoot.appendingPathComponent("EmptyCfg", isDirectory: true)
        try FileManager.default.createDirectory(at: cfgDir, withIntermediateDirectories: true)
        try Data().write(to: cfgDir.appendingPathComponent("config.json"))

        let store = ConfigStore(configDirectory: cfgDir)
        XCTAssertThrowsError(try store.loadConfig())
    }

    func testLegacyManifestIsAdoptedWhenOutputDirectoryMatches() throws {
        let cfgDir = tempRoot.appendingPathComponent("LegacyMatchCfg", isDirectory: true)
        let outDir = tempRoot.appendingPathComponent("LegacyOut", isDirectory: true)
        try FileManager.default.createDirectory(at: cfgDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir)
        var legacy = SyncManifest(version: 1, outputDirectory: outDir.path)
        legacy.proxies["com.test.legacy"] = ManagedProxyRecord(
            targetBundleIdentifier: "com.test.legacy",
            targetPath: "/Applications/Test.app",
            chineseName: "测试",
            proxyBundleName: "Ceshi",
            proxyBundlePath: outDir.appendingPathComponent("Ceshi.app").path,
            proxyBundleIdentifier: "io.github.spotpinyin.proxy.com.test.legacy",
            fullPinyin: "ceshi",
            initials: "cs",
            alternateNames: ["ceshi"],
            fingerprint: "fp1",
            updatedAt: Date()
        )
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        try enc.encode(legacy).write(to: store.legacyManifestFileURL)

        let loaded = try store.loadManifest(outputDirectory: outDir)
        XCTAssertEqual(loaded.proxies.count, 1)
        XCTAssertNotNil(loaded.proxies["com.test.legacy"])
    }

    func testLegacyManifestIsIgnoredWhenOutputDirectoryDiffers() throws {
        let cfgDir = tempRoot.appendingPathComponent("LegacyDiffCfg", isDirectory: true)
        let outDir1 = tempRoot.appendingPathComponent("DirOne", isDirectory: true)
        let outDir2 = tempRoot.appendingPathComponent("DirTwo", isDirectory: true)
        try FileManager.default.createDirectory(at: cfgDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir2, withIntermediateDirectories: true)

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir1)
        var legacy = SyncManifest(version: 1, outputDirectory: outDir1.path)
        legacy.proxies["com.test.dir1"] = ManagedProxyRecord(
            targetBundleIdentifier: "com.test.dir1",
            targetPath: "/Applications/Dir1App.app",
            chineseName: "目录一",
            proxyBundleName: "Muluyi",
            proxyBundlePath: outDir1.appendingPathComponent("Muluyi.app").path,
            proxyBundleIdentifier: "io.github.spotpinyin.proxy.com.test.dir1",
            fullPinyin: "muluyi",
            initials: "mly",
            alternateNames: ["muluyi"],
            fingerprint: "fp1",
            updatedAt: Date()
        )
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        try enc.encode(legacy).write(to: store.legacyManifestFileURL)

        let loadedForDir2 = try store.loadManifest(outputDirectory: outDir2)
        XCTAssertTrue(loadedForDir2.proxies.isEmpty, "Legacy manifest for DirOne must never leak into DirTwo")
    }

    func testSavingIsolatedManifestMigratesAndCleansLegacyManifestForSameDirectory() throws {
        let cfgDir = tempRoot.appendingPathComponent("MigrateCfg", isDirectory: true)
        let outDir = tempRoot.appendingPathComponent("MigrateOut", isDirectory: true)
        try FileManager.default.createDirectory(at: cfgDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir)
        let legacy = SyncManifest(version: 1, outputDirectory: outDir.path)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        try enc.encode(legacy).write(to: store.legacyManifestFileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.legacyManifestFileURL.path))

        try store.saveManifest(SyncManifest(outputDirectory: outDir.path), for: outDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.manifestFileURL(for: outDir).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.legacyManifestFileURL.path))
    }

    func testPersistentConfigPreservesEnglishIMEAndSystemAppsAcrossSubsequentAddCommands() throws {
        let appsDir = tempRoot.appendingPathComponent("PersistApps", isDirectory: true)
        let outDir = tempRoot.appendingPathComponent("PersistOut", isDirectory: true)
        let cfgDir = tempRoot.appendingPathComponent("PersistCfg", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        let mockLauncher = try TestHelpers.makeMockLauncher(in: tempRoot)

        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "Cursor.app", bundleID: "com.todesktop.cursor", bundleName: "Cursor")
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "抖音.app", bundleID: "com.bytedance.douyin.desktop", bundleName: "抖音")

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir)
        try store.saveConfig(UserConfig(includeSystemApps: false, outputDirectory: outDir.path, additionalScanDirectories: [appsDir.path]))

        let exec = CommandExecutor(configStore: store, proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher))
        XCTAssertEqual(exec.execute(["ime", "enable", "com.todesktop.cursor"]).exitCode, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("Cursor.app").path))

        // Subsequent `add` command MUST preserve `Cursor.app` because `ime enable` persisted to config.json!
        XCTAssertEqual(exec.execute(["add", "com.bytedance.douyin.desktop", "dyextra"]).exitCode, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("Cursor.app").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("Douyin.app").path))
    }

    func testDoctorServiceRunsCleanlyOnIsolatedManifest() throws {
        let appsDir = tempRoot.appendingPathComponent("DocApps", isDirectory: true)
        let outDir = tempRoot.appendingPathComponent("DocOut", isDirectory: true)
        let cfgDir = tempRoot.appendingPathComponent("DocCfg", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        let mockLauncher = try TestHelpers.makeMockLauncher(in: tempRoot)

        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "抖音.app", bundleID: "com.bytedance.douyin.desktop", bundleName: "抖音")
        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir)
        let gen = ProxyGenerator(explicitLauncherURL: mockLauncher)
        let engine = SyncEngine(proxyGenerator: gen, configStore: store)
        let plans = engine.buildPlans(apps: AppScanner().scan(directories: [appsDir]), config: UserConfig())
        _ = try engine.applyPlans(plans, outputDirectory: outDir)

        let doctor = DoctorService(configStore: store, proxyGenerator: gen)
        let report = doctor.runDiagnostics(config: UserConfig(), outputDirectoryOverride: outDir.path, verifyAll: true)
        if report.spotlightServiceAvailable {
            XCTAssertFalse(report.hasFailures, "Doctor checks reported unexpected failure: \(report.checks)")
        } else {
            let nonIndexFailures = report.checks.filter { $0.name != "Spotlight Root Index" && $0.status == .fail }
            XCTAssertTrue(nonIndexFailures.isEmpty, "Unexpected non-Spotlight failure: \(nonIndexFailures)")
        }
        XCTAssertEqual(report.verificationRows.count, 1)
        XCTAssertEqual(report.verificationRows[0].signatureStatus, .pass)
    }
}
