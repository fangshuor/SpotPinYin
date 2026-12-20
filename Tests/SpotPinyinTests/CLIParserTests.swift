import XCTest
@testable import SpotPinyinCore

final class CLIParserTests: XCTestCase {
    private var tempRoot: URL!
    private var appsDir: URL!
    private var outDir: URL!
    private var cfgDir: URL!
    private var mockLauncher: URL!
    private var executor: CommandExecutor!

    override func setUpWithError() throws {
        tempRoot = try TestHelpers.makeTempDirectory(prefix: "CLITests")
        appsDir = tempRoot.appendingPathComponent("Apps", isDirectory: true)
        outDir = tempRoot.appendingPathComponent("Proxies", isDirectory: true)
        cfgDir = tempRoot.appendingPathComponent("Config", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        mockLauncher = try TestHelpers.makeMockLauncher(in: tempRoot)

        let store = ConfigStore(configDirectory: cfgDir, defaultOutputDirectory: outDir)
        var initialCfg = UserConfig(includeSystemApps: false, additionalScanDirectories: [appsDir.path])
        initialCfg.outputDirectory = outDir.path
        try store.saveConfig(initialCfg)

        executor = CommandExecutor(
            configStore: store,
            proxyGenerator: ProxyGenerator(explicitLauncherURL: mockLauncher)
        )
    }

    override func tearDownWithError() throws {
        if let tempRoot = tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    // MARK: - Mandatory Checklist #3: Misspelled / Unknown / Conflicting Flags Never Execute Mutations

    func testMisspelledDryRunFlagIsRejectedAndPerformsNoUninstall() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "抖音.app", bundleID: "com.bytedance.douyin.desktop", bundleName: "抖音")
        let syncRes = executor.execute(["sync", "--output-dir", outDir.path])
        XCTAssertEqual(syncRes.exitCode, 0)
        // Wait: scanInstalledApps scans default dirs + additionalScanDirectories; check proxy exists
        let proxyURL = outDir.appendingPathComponent("Douyin.app")
        XCTAssertTrue(FileManager.default.fileExists(atPath: proxyURL.path))

        // Misspelled `--dryrun` MUST fail with exit code 2 and NOT uninstall Douyin.app!
        let badUninstall = executor.execute(["uninstall", "--dryrun"])
        XCTAssertEqual(badUninstall.exitCode, 2)
        XCTAssertTrue(badUninstall.stderr.contains("--dryrun"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: proxyURL.path))
    }

    func testMisspelledFlagOnSyncIsRejected() {
        XCTAssertThrowsError(try CLIParser.parse(["sync", "--froce"])) { err in
            XCTAssertEqual(err as? CLIParseError, .unknownOption(option: "--froce", subcommand: "sync"))
        }
    }

    func testUnknownSubcommandIsRejected() {
        XCTAssertThrowsError(try CLIParser.parse(["destory-everything"])) { err in
            XCTAssertEqual(err as? CLIParseError, .unknownSubcommand("destory-everything"))
        }
    }

    func testMissingOptionValueAtEndOfArgsIsRejected() {
        XCTAssertThrowsError(try CLIParser.parse(["sync", "--output-dir"])) { err in
            XCTAssertEqual(err as? CLIParseError, .missingOptionValue(option: "--output-dir"))
        }
    }

    func testMissingOptionValueFollowedByAnotherFlagIsRejected() {
        XCTAssertThrowsError(try CLIParser.parse(["sync", "--output-dir", "--force"])) { err in
            XCTAssertEqual(err as? CLIParseError, .missingOptionValue(option: "--output-dir"))
        }
    }

    func testEmptyEqualsValueOptionIsRejected() {
        XCTAssertThrowsError(try CLIParser.parse(["sync", "--naming="])) { err in
            XCTAssertEqual(err as? CLIParseError, .missingOptionValue(option: "--naming"))
        }
    }

    func testInvalidNamingStyleValueIsRejected() {
        XCTAssertThrowsError(try CLIParser.parse(["sync", "--naming", "martian"])) { err in
            XCTAssertEqual(err as? CLIParseError, .invalidOptionValue(option: "--naming", value: "martian", expected: "auto, pinyin, or chinese"))
        }
    }

    func testConflictingSystemFlagsAreRejected() {
        XCTAssertThrowsError(try CLIParser.parse(["scan", "--system", "--no-system"])) { err in
            XCTAssertEqual(err as? CLIParseError, .conflictingOptions("--system", "--no-system"))
        }
    }

    func testConflictingEnglishIMEFlagsAreRejected() {
        XCTAssertThrowsError(try CLIParser.parse(["sync", "--english-ime", "--no-english-ime"])) { err in
            XCTAssertEqual(err as? CLIParseError, .conflictingOptions("--english-ime", "--no-english-ime"))
        }
    }

    func testConflictingPreferListAndClearFlagsAreRejected() {
        XCTAssertThrowsError(try CLIParser.parse(["prefer", "--list", "--clear", "ts"])) { err in
            XCTAssertEqual(err as? CLIParseError, .conflictingOptions("--list", "--clear"))
        }
    }

    func testUnexpectedExtraPositionalArgumentsOnSyncAndCleanAreRejected() {
        XCTAssertThrowsError(try CLIParser.parse(["sync", "extraArg"]))
        XCTAssertThrowsError(try CLIParser.parse(["clean", "extraArg"]))
        XCTAssertThrowsError(try CLIParser.parse(["uninstall", "extraArg"]))
    }

    func testUnsupportedOptionForSubcommandIsRejected() {
        // --purge is only valid on `uninstall`, never on `clean` or `sync`
        XCTAssertThrowsError(try CLIParser.parse(["clean", "--purge"]))
        XCTAssertThrowsError(try CLIParser.parse(["sync", "--purge"]))
    }

    // MARK: - Mandatory Checklist #2: Universal `--dry-run` Never Writes or Deletes Any Files

    func testUninstallDryRunDeletesNothingIncludingWithPurge() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "抖音.app", bundleID: "com.bytedance.douyin.desktop", bundleName: "抖音")
        XCTAssertEqual(executor.execute(["sync"]).exitCode, 0)
        let proxyURL = outDir.appendingPathComponent("Douyin.app")
        XCTAssertTrue(FileManager.default.fileExists(atPath: proxyURL.path))

        let dryRes = executor.execute(["uninstall", "--purge", "--dry-run"])
        XCTAssertEqual(dryRes.exitCode, 0)
        XCTAssertTrue(dryRes.stdout.contains("[DRY-RUN]"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: proxyURL.path), "uninstall --dry-run must NOT delete proxy")
        XCTAssertTrue(FileManager.default.fileExists(atPath: cfgDir.appendingPathComponent("config.json").path), "uninstall --purge --dry-run must NOT delete config")
    }

    func testAddDryRunDoesNotModifyConfigOrCreateProxies() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "抖音.app", bundleID: "com.bytedance.douyin.desktop", bundleName: "抖音")
        let beforeConfig = try executor.configStore.loadConfig()

        let dryAdd = executor.execute(["add", "com.bytedance.douyin.desktop", "mycustomdy", "--dry-run"])
        XCTAssertEqual(dryAdd.exitCode, 0)
        XCTAssertTrue(dryAdd.stdout.contains("[DRY-RUN]"))

        let afterConfig = try executor.configStore.loadConfig()
        XCTAssertEqual(beforeConfig, afterConfig)
        XCTAssertFalse(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("Douyin.app").path))
    }

    func testRemoveAndExcludeDryRunDoNotModifyConfig() throws {
        _ = try TestHelpers.createDummyApp(in: appsDir, bundleFileName: "抖音.app", bundleID: "com.bytedance.douyin.desktop", bundleName: "抖音")
        XCTAssertEqual(executor.execute(["add", "com.bytedance.douyin.desktop", "dycustom", "--no-sync"]).exitCode, 0)
        let savedConfig = try executor.configStore.loadConfig()

        XCTAssertEqual(executor.execute(["remove", "com.bytedance.douyin.desktop", "dycustom", "--dry-run"]).exitCode, 0)
        XCTAssertEqual(try executor.configStore.loadConfig(), savedConfig)

        XCTAssertEqual(executor.execute(["exclude", "com.bytedance.douyin.desktop", "--dry-run"]).exitCode, 0)
        XCTAssertEqual(try executor.configStore.loadConfig(), savedConfig)
    }

    func testIMEAndPreferAndConfigSetDryRunDoNotModifyConfig() throws {
        let before = try executor.configStore.loadConfig()

        XCTAssertEqual(executor.execute(["ime", "enable", "com.todesktop.cursor", "--dry-run", "--no-sync"]).exitCode, 0)
        XCTAssertEqual(try executor.configStore.loadConfig(), before)

        XCTAssertEqual(executor.execute(["prefer", "ts", "com.apple.iBooksX", "--dry-run", "--no-sync"]).exitCode, 0)
        XCTAssertEqual(try executor.configStore.loadConfig(), before)

        XCTAssertEqual(executor.execute(["config", "set", "naming", "pinyin", "--dry-run"]).exitCode, 0)
        XCTAssertEqual(try executor.configStore.loadConfig(), before)
    }

    // MARK: - Subcommand Execution Round-Trips

    func testConfigSetAndShowAndResetWorkflow() throws {
        XCTAssertEqual(executor.execute(["config", "set", "english-ime", "true"]).exitCode, 0)
        XCTAssertEqual(executor.execute(["config", "set", "naming", "pinyin"]).exitCode, 0)
        XCTAssertEqual(executor.execute(["config", "set", "scan-depth", "3"]).exitCode, 0)

        let updated = try executor.configStore.loadConfig()
        XCTAssertTrue(updated.includeEnglishIMEApps)
        XCTAssertEqual(updated.namingStyle, .pinyin)
        XCTAssertEqual(updated.maxScanDepth, 3)

        let showRes = executor.execute(["config", "show"])
        XCTAssertEqual(showRes.exitCode, 0)
        XCTAssertTrue(showRes.stdout.contains("naming:        pinyin"))

        XCTAssertEqual(executor.execute(["config", "reset"]).exitCode, 0)
        let reset = try executor.configStore.loadConfig()
        XCTAssertEqual(reset.namingStyle, .auto)
        XCTAssertFalse(reset.includeEnglishIMEApps)
    }

    func testConfigSetRejectsUnsafeOutputDir() {
        let res = executor.execute(["config", "set", "output-dir", "/Applications"])
        XCTAssertNotEqual(res.exitCode, 0)
        XCTAssertTrue(res.stderr.contains("unsafe output directory") || res.stderr.contains("Refusing"))
    }

    func testPreferSetListAndClearWorkflow() throws {
        XCTAssertEqual(executor.execute(["prefer", "ts", "com.apple.iBooksX", "--no-sync"]).exitCode, 0)
        let listRes = executor.execute(["prefer", "--list"])
        XCTAssertEqual(listRes.exitCode, 0)
        XCTAssertTrue(listRes.stdout.contains("'ts' -> com.apple.iBooksX"))

        XCTAssertEqual(executor.execute(["prefer", "--clear", "ts", "--no-sync"]).exitCode, 0)
        let afterClear = try executor.configStore.loadConfig()
        XCTAssertNil(afterClear.preferredAliasOwners["ts"])
    }

    func testPinyinHelpAndVersionCommands() {
        let ver = executor.execute(["--version"])
        XCTAssertEqual(ver.exitCode, 0)
        XCTAssertTrue(ver.stdout.contains("spotpinyin"))

        let help = executor.execute(["--help"])
        XCTAssertEqual(help.exitCode, 0)
        XCTAssertTrue(help.stdout.contains("USAGE:"))

        let py = executor.execute(["pinyin", "網易雲音樂"])
        XCTAssertEqual(py.exitCode, 0)
        XCTAssertTrue(py.stdout.contains("wangyiyunyinyue"))
    }
}
