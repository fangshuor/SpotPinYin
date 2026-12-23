import CoreSpotlight
import XCTest
@testable import SpotPinyinCore

private final class MockCoreSpotlightIndexer: CoreSpotlightIndexing, @unchecked Sendable {
    var indexedIDs: Set<String> = []
    func indexItems(_ items: [CSSearchableItem]) throws {
        for item in items { indexedIDs.insert(item.uniqueIdentifier) }
    }
    func deleteItems(identifiers: [String]) throws {
        for id in identifiers { indexedIDs.remove(id) }
    }
    func deleteDomain(_ domainIdentifier: String) throws {
        indexedIDs.removeAll()
    }
}

final class ShortcutReviewTests: XCTestCase {
    private var root: URL!
    private var apps: URL!
    private var engine: SyncEngine!
    private var store: ConfigStore!
    private let books = "test.books"
    private let tips = "test.tips"

    override func setUpWithError() throws {
        root = try TestHelpers.makeTempDirectory()
        apps = root.appendingPathComponent("Applications")
        try TestHelpers.createDummyApp(in: apps, bundleFileName: "Books.app", bundleID: books, bundleName: "图书")
        try TestHelpers.createDummyApp(in: apps, bundleFileName: "Tips.app", bundleID: tips, bundleName: "提示")
        store = ConfigStore(configDirectory: root.appendingPathComponent("Settings"),
                            defaultOutputDirectory: root.appendingPathComponent("Shortcuts"))
        engine = SyncEngine(scanner: AppScanner(scanRoots: [apps]), configStore: store)
    }

    override func tearDownWithError() throws {
        if let root { try FileManager.default.removeItem(at: root) }
    }

    private func preview(_ draft: UserConfig? = nil) throws -> ShortcutReview {
        let saved = try store.loadConfig()
        return try ShortcutReview(engine: engine, saved: saved, draft: draft ?? saved)
    }

    func testPreviewIsReadOnlyAndShowsRealConflict() throws {
        let r = try preview()
        XCTAssertEqual(Set(r.collisions["ts"] ?? []), [books, tips])
        XCTAssertEqual(r.summary.created.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.configDirectory.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: r.directory.path))
    }

    func testAssignmentDoesNotAdvertiseSuppressedInitials() throws {
        let r = try preview(UserConfig(preferredAliasOwners: ["ts": books]))
        XCTAssertNil(r.collisions["ts"])
        XCTAssertTrue(try XCTUnwrap(r.plans[books]).searchTerms.contains("ts"))
        XCTAssertFalse(try XCTUnwrap(r.plans[tips]).searchTerms.contains("ts"))
        XCTAssertTrue(try XCTUnwrap(r.plans[tips]).searchTerms.contains("tishi"))
    }

    func testApplyRescanEditUninstallPreservesOriginalsAndPreferences() throws {
        var config = UserConfig(preferredAliasOwners: ["ts": books])
        config.appOverrides[books] = UserAppOverride(extraAliases: ["read now"])
        let r = try preview(config)
        XCTAssertTrue(try XCTUnwrap(r.plans[books]).searchTerms.contains("read now"))
        XCTAssertTrue(try r.apply().isEmpty)
        XCTAssertEqual(try store.loadConfig(), config)
        let synced = try preview()
        XCTAssertEqual(synced.summary.unchanged.count, 2)
        XCTAssertEqual(synced.installed.count, 2)
        config.appOverrides[tips] = UserAppOverride(excluded: true)
        let edited = try preview(config)
        XCTAssertEqual(edited.summary.removedPaths.count, 1)
        XCTAssertTrue(try edited.apply().isEmpty)
        let one = try preview()
        XCTAssertEqual(one.installed.count, 1)
        XCTAssertTrue(try one.apply(removingAll: true).isEmpty)
        XCTAssertTrue(try preview().installed.isEmpty)
        XCTAssertEqual(try store.loadConfig(), config)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: apps.path).count, 2)
    }

    func testConcurrentCLIConfigCannotBeOverwritten() throws {
        let r = try preview()
        let changed = UserConfig(includeSystemApps: false)
        try store.saveConfig(changed)
        XCTAssertThrowsError(try r.apply())
        XCTAssertThrowsError(try r.apply(removingAll: true))
        XCTAssertEqual(try store.loadConfig(), changed)
    }

    func testNewAppRequiresAnotherReview() throws {
        let r = try preview()
        try TestHelpers.createDummyApp(in: apps, bundleFileName: "音乐.app", bundleID: "test.music", bundleName: "音乐")
        XCTAssertThrowsError(try r.apply())
        XCTAssertFalse(FileManager.default.fileExists(atPath: r.directory.path))
    }

    func testRemoveAliasesPreservesOtherPerAppRules() throws {
        let entry = UserAppOverride(pinyinOverride: "custom", extraAliases: ["extra"], excluded: true, enableEnglishIME: false)
        try store.saveConfig(UserConfig(appOverrides: [books: entry]))
        let cli = CommandExecutor(configStore: store, scanner: engine.scanner)
        XCTAssertEqual(cli.execute(["remove", books, "--no-sync"]).exitCode, 0)
        var expected = entry
        expected.extraAliases = []
        XCTAssertEqual(try store.loadConfig().appOverrides[books], expected)
    }

    func testAmbiguousNameDoesNotBindToArbitraryApp() throws {
        try TestHelpers.createDummyApp(in: apps, bundleFileName: "Other.app", bundleID: "test.other", bundleName: "图书")
        let cli = CommandExecutor(configStore: store, scanner: engine.scanner)
        let ambiguous = cli.execute(["add", "图书", "read", "--no-sync"])
        XCTAssertNotEqual(ambiguous.exitCode, 0)
        XCTAssertTrue(ambiguous.stderr.contains("test.other"))
        XCTAssertNotEqual(cli.execute(["add", "  ", "read", "--no-sync"]).exitCode, 0)
        XCTAssertTrue(try store.loadConfig().appOverrides.isEmpty)
    }

    func testUnmatchedNameGetsActionableNotice() {
        let cli = CommandExecutor(configStore: store, scanner: engine.scanner)
        let result = cli.execute(["add", "Typo", "read", "--dry-run", "--no-sync"])
        XCTAssertTrue(result.stdout.contains("no installed app matches"))
    }
}

extension ShortcutReviewTests {
    func testSearchRespectsScopeAndIMEWhitespace() throws {
        let r = try preview()
        XCTAssertEqual(r.search("TÚ SHŪ", scope: .selected).first?.bundleIdentifier, books)
        XCTAssertEqual(r.search("t s", scope: .conflicts).count, 2)
        XCTAssertTrue(r.search("test", scope: .all).isEmpty)
        XCTAssertEqual(r.search("test.books", scope: .all).count, 1)
        let hidden = try r.editing(UserConfig(appOverrides: [books: UserAppOverride(excluded: true)]))
        XCTAssertTrue(hidden.search("图书", scope: .selected).isEmpty)
        XCTAssertEqual(hidden.search("图书", scope: .all).count, 1)
        XCTAssertTrue(hidden.search("", scope: .conflicts).isEmpty)
    }

    func testExactSearchTermWinsOverSubstringAndPrefix() throws {
        let config = UserConfig(appOverrides: [books: UserAppOverride(extraAliases: ["abcde"]),
                                               tips: UserAppOverride(extraAliases: ["abc"])])
        XCTAssertEqual(try preview(config).search("ABC", scope: .all).first?.bundleIdentifier, tips)
    }

    func testSuppressedAliasIsNotSuggested() throws {
        let config = UserConfig(preferredAliasOwners: ["ts": books])
        let r = try preview(config)
        XCTAssertFalse(try XCTUnwrap(r.plans[tips]).suggestedTerms.contains("ts"))
        XCTAssertEqual(r.search("ts", scope: .selected).map(\.bundleIdentifier), [books])
    }

    func testEditUsesSnapshotButSaveChecksNewInstallation() throws {
        let initial = try preview()
        try TestHelpers.createDummyApp(in: apps, bundleFileName: "音乐.app", bundleID: "test.music", bundleName: "音乐")
        let edit = try initial.editing(UserConfig(preferredAliasOwners: ["ts": tips]))
        XCTAssertEqual(edit.apps.count, 2)
        XCTAssertThrowsError(try edit.apply())
        XCTAssertEqual(try preview().apps.count, 3)
    }

    func testInvalidSearchCannotReportMatch() {
        for key in ["", "*", "wx*", "  "] {
            XCTAssertEqual(DoctorService.matchStatus(keyword: key, expectedPath: root.path, directory: root), .unavailable)
        }
    }

    func testOneClickRemovalSucceedsWithUnsavedDraftAndPurgesCleanly() throws {
        let initial = try preview()
        XCTAssertTrue(try initial.apply().isEmpty)

        // Make an unsaved draft edit, then immediately trigger one-click removal with purgeConfig = true
        let synced = try preview()
        XCTAssertEqual(synced.installed.count, 2)
        let dirtyReview = try synced.editing(UserConfig(preferredAliasOwners: ["ts": books]))
        XCTAssertNotEqual(dirtyReview.saved, dirtyReview.draft)

        XCTAssertTrue(try dirtyReview.apply(removingAll: true, purgeConfig: true).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dirtyReview.directory.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.configFileURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.configDirectory.path))

        // Verify CLI `uninstall --purge` also leaves zero empty state directories behind
        let reSynced = try preview()
        XCTAssertTrue(try reSynced.apply().isEmpty)
        let cli = CommandExecutor(configStore: store, scanner: engine.scanner)
        XCTAssertEqual(cli.execute(["uninstall", "--purge"]).exitCode, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reSynced.directory.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.configDirectory.path))
    }

    func testCoreSpotlightBackendIdentifierRoundTripAndSandboxedSyncLifecycle() throws {
        let bookApp = try XCTUnwrap(engine.scanner.scan(directories: [apps]).first { $0.bundleIdentifier == books })
        let uid = CoreSpotlightSyncService.encodeUniqueIdentifier(
            bundleIdentifier: bookApp.bundleIdentifier,
            targetPath: bookApp.bundleURL.path
        )
        let decoded = try XCTUnwrap(CoreSpotlightSyncService.decodeUniqueIdentifier(uid))
        XCTAssertEqual(decoded.bundleIdentifier, books)
        XCTAssertEqual(decoded.targetPath, bookApp.bundleURL.path)
        XCTAssertEqual(CoreSpotlightSyncService.resolveTargetApplicationURL(fromUniqueIdentifier: uid)?.standardizedFileURL,
                       bookApp.bundleURL.standardizedFileURL)

        // Verify mismatched Bundle ID on disk is rejected safely
        let wrongUID = CoreSpotlightSyncService.encodeUniqueIdentifier(
            bundleIdentifier: "com.nonexistent.mismatch",
            targetPath: bookApp.bundleURL.path
        )
        XCTAssertNil(CoreSpotlightSyncService.resolveTargetApplicationURL(fromUniqueIdentifier: wrongUID))

        // Exercise SyncEngine in CoreSpotlight (App Sandbox) mode
        let mockIndexer = MockCoreSpotlightIndexer()
        let csOut = root.appendingPathComponent("CoreSpotlightState")
        let csStore = ConfigStore(configDirectory: root.appendingPathComponent("CSSettings"),
                                  defaultOutputDirectory: csOut)
        let csEngine = SyncEngine(scanner: AppScanner(scanRoots: [apps]),
                                  configStore: csStore,
                                  useCoreSpotlightBackend: true,
                                  coreSpotlightIndexer: mockIndexer)
        let plans = csEngine.buildPlans(apps: csEngine.scanner.scanInstalledApps(), config: UserConfig())
        XCTAssertEqual(plans.count, 2)
        let item = CoreSpotlightSyncService.buildSearchableItem(for: plans[0])
        XCTAssertEqual(item.domainIdentifier, CoreSpotlightSyncService.domainIdentifier)
        XCTAssertNotNil(item.attributeSet.keywords)

        let dry = try csEngine.applyPlans(plans, outputDirectory: csOut, dryRun: true)
        XCTAssertEqual(dry.created.count, 2)
        XCTAssertTrue(mockIndexer.indexedIDs.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: csStore.configDirectory.path))

        let synced = try csEngine.applyPlans(plans, outputDirectory: csOut)
        XCTAssertFalse(synced.hasFailures)
        XCTAssertEqual(synced.created.count, 2)
        XCTAssertEqual(mockIndexer.indexedIDs.count, 2)
        XCTAssertEqual(try csStore.loadManifest(outputDirectory: csOut).proxies.count, 2)

        let second = try csEngine.applyPlans(plans, outputDirectory: csOut)
        XCTAssertEqual(second.unchanged.count, 2)

        let uninstalled = try csEngine.uninstall(config: UserConfig(), purgeConfig: true)
        XCTAssertEqual(uninstalled.removedPaths.count, 2)
        XCTAssertTrue(mockIndexer.indexedIDs.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: csStore.configDirectory.path))
    }
}
