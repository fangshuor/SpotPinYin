import CoreSpotlight
import SwiftUI
import SpotPinyinCore

@MainActor
final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    let model = LibraryModel()
    @Published var confirmQuit = false
    @Published var requestedAction: ManagerMenuAction?
    var writing = false
    var dirty = false
    private var window: NSWindow?
    private var securityScopedURLs: [URL] = []
    private var launchedForSpotlightContinuation = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        if RuntimeEnvironment.isAppSandboxed {
            securityScopedURLs = CoreSpotlightSyncService.startAccessingSavedSecurityScopedDirectories()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let content = LibraryView(delegate: self, model: model).frame(minWidth: 800, minHeight: 560)
        let controller = NSHostingController(rootView: content)
        let main = NSWindow(contentViewController: controller)
        main.title = "SpotPinyin"
        main.identifier = NSUserInterfaceItemIdentifier("manager")
        main.delegate = self
        main.isReleasedWhenClosed = false
        main.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        main.toolbarStyle = .unified
        main.setContentSize(NSSize(width: 940, height: 650))
        main.center()
        main.setFrameAutosaveName("SpotPinyinMainWindow")
        window = main

        if RuntimeEnvironment.isAppSandboxed {
            // Defer window presentation briefly so a Spotlight CoreSpotlight item click launches the target app seamlessly without flashing the manager window.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self, !self.launchedForSpotlightContinuation else { return }
                main.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
        } else {
            main.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func application(_ application: NSApplication, continue userActivity: NSUserActivity, restorationHandler: @escaping ([NSUserActivityRestoring]) -> Void) -> Bool {
        guard userActivity.activityType == CSSearchableItemActionType,
              let uid = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              let targetURL = CoreSpotlightSyncService.resolveTargetApplicationURL(fromUniqueIdentifier: uid) else {
            return false
        }

        let windowWasVisible = window?.isVisible == true
        if !windowWasVisible {
            launchedForSpotlightContinuation = true
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.promptsUserIfNeeded = true
        NSWorkspace.shared.openApplication(at: targetURL, configuration: config) { [weak self] _, _ in
            DispatchQueue.main.async {
                if !windowWasVisible {
                    NSApp.terminate(nil)
                } else {
                    self?.launchedForSpotlightContinuation = false
                }
            }
        }
        return true
    }

    func authorizeAdditionalDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择要额外扫描的应用文件夹"
        panel.message = "SpotPinyin 仅以只读方式扫描该目录下的 .app 应用名称与图标，不会修改任何原文件。"
        panel.prompt = "授权扫描"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if url.startAccessingSecurityScopedResource() {
                securityScopedURLs.append(url)
            }
            let savedPath = try CoreSpotlightSyncService.saveSecurityScopedDirectory(url)
            var draft = model.review?.draft ?? (try? ConfigStore().loadConfig()) ?? UserConfig()
            if !draft.additionalScanDirectories.contains(savedPath) {
                draft.additionalScanDirectories.append(savedPath)
                try ConfigStore().saveConfig(draft)
            }
            model.refresh()
        } catch {
            model.error = error.localizedDescription
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window?.makeKeyAndOrderFront(nil)
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { canExit() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        canExit() ? .terminateNow : .terminateCancel
    }

    private func canExit() -> Bool {
        guard !writing else { return false }
        if dirty {
            window?.makeKeyAndOrderFront(nil)
            confirmQuit = true
        }
        return !dirty
    }
}

enum ManagerMenuAction: Equatable {
    case focusSearch
    case rescan
    case reviewSync
    case diagnose
    case revealInFinder
    case removeAll
}

@main
struct Manager: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {}
                CommandGroup(replacing: .newItem) {
                    Button("重新扫描") { delegate.requestedAction = .rescan }
                        .keyboardShortcut("r", modifiers: .command)
                        .disabled(!delegate.model.busy.isEmpty)
                    Button("核对更改并同步…") { delegate.requestedAction = .reviewSync }
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(!delegate.model.busy.isEmpty || !delegate.model.hasPendingChanges)
                    Divider()
                    Button("检查已同步的快捷方式") { delegate.requestedAction = .diagnose }
                        .keyboardShortcut("d", modifiers: [.command, .shift])
                        .disabled(!delegate.model.busy.isEmpty || !delegate.model.hasInstalledShortcuts)
                    if RuntimeEnvironment.isAppSandboxed {
                        Button("授权扫描其他应用文件夹…") { delegate.authorizeAdditionalDirectory() }
                            .disabled(!delegate.model.busy.isEmpty)
                    } else {
                        Button("在访达中显示快捷方式") { delegate.requestedAction = .revealInFinder }
                            .disabled(!delegate.model.hasInstalledShortcuts)
                    }
                    Divider()
                    Button("移除所有快捷方式…") { delegate.requestedAction = .removeAll }
                        .disabled(!delegate.model.busy.isEmpty || !delegate.model.hasInstalledShortcuts)
                }
                CommandGroup(after: .textEditing) {
                    Divider()
                    Button("搜索应用") { delegate.requestedAction = .focusSearch }
                        .keyboardShortcut("f", modifiers: .command)
                }
                // App Review 5.1.1(i): the privacy policy must be reachable from inside the app.
                CommandGroup(replacing: .help) {
                    Link("使用帮助与支持", destination: URL(string: "https://github.com/fangshuor/SpotPinYin/blob/main/SUPPORT.md")!)
                    Link("隐私政策", destination: URL(string: "https://github.com/fangshuor/SpotPinYin/blob/main/PRIVACY.md")!)
                }
            }
    }
}

@MainActor
final class LibraryModel: ObservableObject {
    @Published var review: ShortcutReview?
    @Published var busy = ""
    @Published var message = ""
    @Published var error = ""
    @Published var report: DoctorReport?
    @Published var history: [UserConfig] = []
    @Published var generation = 0
    @Published var inputs: [String: String] = [:]
    var dirty: Bool { review?.draft != review?.saved }
    var hasInstalledShortcuts: Bool { !(review?.installed.isEmpty ?? true) }
    var hasPendingChanges: Bool {
        guard let r = review else { return false }
        let s = r.summary
        return dirty || !s.created.isEmpty || !s.updated.isEmpty || !s.removedPaths.isEmpty || s.hasFailures
    }

    func undo() {
        guard let last = history.last else { return }
        refresh(last, undoing: true)
    }

    func refresh(_ draft: UserConfig? = nil, undoing: Bool = false) {
        guard busy.isEmpty else { return }
        let current = review
        guard draft == nil || current?.draft != draft else { return }
        busy = draft == nil ? "正在扫描应用…" : "正在更新预览…"
        message = ""
        let previous = review?.saved
        Task {
            defer { busy = "" }
            do {
                review = try await Task.detached {
                    let saved = try ConfigStore().loadConfig()
                    if draft != nil && saved != previous { throw ShortcutReview.ReviewError.stale }
                    if let current, let draft { return try current.editing(draft) }
                    return try ShortcutReview(saved: saved, draft: saved)
                }.value
                if draft == nil { history.removeAll(); generation += 1 }
                else if undoing { _ = history.popLast() }
                else if let current { history.append(current.draft) }
                if !dirty { history.removeAll() }
            } catch { self.error = error.localizedDescription }
        }
    }

    func apply(_ current: ShortcutReview, remove: Bool, purgeConfig: Bool = false, delegate: Delegate) {
        guard busy.isEmpty else { return }
        delegate.writing = true
        let window = NSApp.windows.first { $0.identifier?.rawValue == "manager" } ?? NSApp.mainWindow
        window?.standardWindowButton(.closeButton)?.isEnabled = false
        busy = remove ? "正在移除快捷方式…" : "正在生成并验证快捷方式…"
        Task {
            defer {
                delegate.writing = false
                window?.standardWindowButton(.closeButton)?.isEnabled = true
                busy = ""
            }
            do {
                let failures = try await Task.detached { try current.apply(removingAll: remove, purgeConfig: purgeConfig) }.value
                review = try await Task.detached {
                    let saved = try ConfigStore().loadConfig()
                    return try ShortcutReview(saved: saved, draft: saved)
                }.value
                history.removeAll()
                if purgeConfig { inputs.removeAll() }
                generation += 1
                if failures.isEmpty {
                    if remove {
                        message = purgeConfig
                            ? "已彻底移除所有快捷方式与个人设置，可直接将 SpotPinyin 移至废纸篓。"
                            : "已移除所有快捷方式，保留了原应用和个人设置。"
                    } else {
                        message = "同步完成，可直接在 Spotlight 中按键搜索。"
                    }
                } else {
                    self.error = failures.map { $0.path + "\n" + $0.reason }.joined(separator: "\n")
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    func diagnose() {
        guard busy.isEmpty else { return }
        busy = "正在核对 Spotlight 索引与签名…"
        Task {
            guard let saved = review?.saved else { busy = ""; return }
            let result = await Task.detached { DoctorService().runDiagnostics(config: saved, verifyAll: true) }.value
            busy = ""
            report = result
        }
    }
}
