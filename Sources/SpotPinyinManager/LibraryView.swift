import SwiftUI
import SpotPinyinCore

struct LibraryView: View {
    @ObservedObject var delegate: Delegate
    @ObservedObject var model: LibraryModel
    @State private var query = ""
    @State private var selection: String?
    @State private var scope = AppScope.selected
    @State private var sheet: Action?
    @State private var purgeSettings = false
    @State private var discardAndQuit = false
    @State private var columns = NavigationSplitViewVisibility.all
    @FocusState private var searching: Bool

    enum Action: String, Identifiable {
        case sync, remove, report, reload, quit
        var id: String { rawValue }
    }

    var body: some View {
        Group {
            if let r = model.review {
                browser(r)
            } else if model.busy.isEmpty {
                Button("重新扫描") { model.refresh() }
            } else { Color.clear }
        }
        .disabled(!model.busy.isEmpty)
        .overlay {
            if !model.busy.isEmpty && model.busy != "正在更新预览…" {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text(model.busy)
                }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14)).shadow(color: .black.opacity(0.08), radius: 12)
            }
        }
        .onAppear { if model.review == nil { model.refresh() } }
        .onChange(of: delegate.confirmQuit) { show in
            if show {
                if sheet == nil { sheet = .quit }
                delegate.confirmQuit = false
            }
        }
        .onChange(of: delegate.requestedAction) { req in
            guard let req else { return }
            delegate.requestedAction = nil
            guard model.busy.isEmpty, sheet == nil else { return }
            switch req {
            case .focusSearch:
                columns = .all
                searching = true
            case .rescan:
                if model.dirty { sheet = .reload } else { model.refresh() }
            case .reviewSync:
                if model.hasPendingChanges { sheet = .sync }
            case .diagnose:
                if model.hasInstalledShortcuts { model.diagnose() }
            case .revealInFinder:
                if let r = model.review, !r.installed.isEmpty {
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: r.directory.path)
                }
            case .removeAll:
                if model.hasInstalledShortcuts {
                    purgeSettings = false
                    sheet = .remove
                }
            }
        }
        .onChange(of: model.report) { if $0 != nil { sheet = .report } }
        .onChange(of: model.dirty) { dirty in
            delegate.dirty = dirty
            if let window = NSApp.mainWindow {
                window.isDocumentEdited = dirty
            }
        }
        .alert("操作未完成", isPresented: Binding(get: { !model.error.isEmpty }, set: { if !$0 { model.error = "" } })) {
            Button("好") {}
        } message: { Text(model.error) }
        .sheet(item: $sheet, onDismiss: {
            model.report = nil
            if discardAndQuit {
                delegate.dirty = false
                NSApp.terminate(nil)
            }
        }) { action in
            if let r = model.review { confirmation(r, action) }
        }
    }

    func browser(_ r: ShortcutReview) -> some View {
        let filtered = r.search(query, scope: scope)
        let active = filtered.first { $0.bundleIdentifier == selection } ?? filtered.first
        return NavigationSplitView(columnVisibility: $columns) {
            VStack(spacing: 10) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("应用、拼音或首字母", text: $query)
                        .textFieldStyle(.plain).focused($searching)
                        .onChange(of: query) { _ in selection = nil }
                        .onExitCommand { query = ""; searching = false }
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("清除搜索")
                    }
                }.padding(.horizontal, 9).frame(height: 30)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(searching ? Color.accentColor : .clear))
                    .padding(.horizontal, 14)
                Picker("显示应用", selection: $scope) {
                    Text("已选 \(r.plans.count)").tag(AppScope.selected)
                    Text("全部").tag(AppScope.all)
                    Text("冲突 \(r.collisions.count)").tag(AppScope.conflicts)
                }.labelsHidden().pickerStyle(.segmented).padding(.horizontal, 14)
                List(filtered, id: \.bundleIdentifier, selection: Binding(get: { active?.bundleIdentifier }, set: { selection = $0 })) { app in
                    SidebarRow(app: app, plan: r.plans[app.bundleIdentifier], conflict: r.conflictingIDs.contains(app.bundleIdentifier))
                }.listStyle(.sidebar)
                Divider()
                Toggle("包含系统应用", isOn: Binding(get: { r.draft.includeSystemApps }, set: { value in
                    var draft = r.draft
                    draft.includeSystemApps = value
                    model.refresh(draft)
                })).toggleStyle(.switch).controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.bottom, 14)
            }.padding(.top, 10)
                .navigationSplitViewColumnWidth(min: 254, ideal: 278, max: 350)
                .navigationTitle("SpotPinyin")
        } detail: {
            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    Text(scope == .conflicts ? "搜索词冲突" : "应用详情").font(.headline)
                    Spacer()
                    Button { columns = .all; searching = true } label: { Label("搜索", systemImage: "magnifyingglass") }
                        .help("搜索应用  ⌘F")
                    Button { model.undo() } label: { Label("撤销上次设置", systemImage: "arrow.uturn.backward") }
                        .disabled(model.history.isEmpty).help("撤销上次设置")
                    Button { if model.dirty { sheet = .reload } else { model.refresh() } } label: {
                        Label("重新扫描", systemImage: "arrow.clockwise")
                    }.help("重新扫描  ⌘R")
                    Menu {
                        Button("检查已同步的快捷方式") { model.diagnose() }.disabled(r.installed.isEmpty)
                        if RuntimeEnvironment.isAppSandboxed {
                            Button("授权扫描其他应用文件夹…") { delegate.authorizeAdditionalDirectory() }
                        } else {
                            Button("在访达中显示快捷方式") { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: r.directory.path) }
                                .disabled(r.installed.isEmpty)
                        }
                        Divider()
                        Button("移除所有快捷方式…", role: .destructive) {
                            purgeSettings = false
                            sheet = .remove
                        }.disabled(r.installed.isEmpty)
                    } label: { Label("管理", systemImage: "ellipsis.circle") }.help("管理快捷方式")
                        .menuStyle(.borderlessButton).fixedSize()
                }.labelStyle(.iconOnly).buttonStyle(.borderless)
                    .padding(.horizontal, 24).frame(height: 44).background(.bar)
                if let app = active {
                    ScrollView {
                        if r.installed.isEmpty && !r.plans.isEmpty {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "command").font(.title2).foregroundStyle(Color.accentColor)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("让 Spotlight 认识拼音").font(.headline)
                                    Text("选择应用，核对更改后同步。之后按 ⌘ 空格，输入下方的拼音或首字母即可。可以随时退出 SpotPinyin。")
                                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                }
                            }.frame(maxWidth: 700, alignment: .leading).padding(.horizontal, 30).padding(.top, 18)
                        }
                        Detail(app: app, review: r, model: model, query: query) {
                            if scope != .all { scope = .all }
                            selection = app.bundleIdentifier
                        }
                        .frame(maxWidth: 700, alignment: .leading).padding(.horizontal, 30).padding(.vertical, 22)
                    }.id(app.bundleIdentifier)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: scope == .conflicts && query.isEmpty ? "checkmark.circle" : "magnifyingglass")
                            .font(.system(size: 36)).foregroundStyle(.secondary)
                        Text(scope == .conflicts && query.isEmpty ? "没有重复的搜索词" : "当前列表没有匹配的应用").font(.title3.bold())
                        Button(scope == .all ? "清除搜索" : "搜索全部应用") {
                            if scope == .all { query = "" }
                            scope = .all
                            searching = true
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Divider()
                footer(r)
            }
        }.navigationSplitViewStyle(.balanced)
    }

    func footer(_ r: ShortcutReview) -> some View {
        let s = r.summary
        let pending = model.dirty || !s.created.isEmpty || !s.updated.isEmpty || !s.removedPaths.isEmpty || s.hasFailures
        let counts = [("新增", s.created.count), ("更新", s.updated.count), ("移除", s.removedPaths.count)]
            .filter { $0.1 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: "  ·  ")
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.message.isEmpty ? (model.dirty ? "更改尚未保存" : r.installed.isEmpty ? "首次同步" : "本机已有 \(r.installed.count) 个快捷方式") : model.message).fontWeight(.medium)
                Text(!counts.isEmpty ? counts : (pending ? "核对设置后再保存" : "按 ⌘ 空格，在 Spotlight 中搜索"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if !r.installed.isEmpty {
                Button("一键移除…", role: .destructive) {
                    purgeSettings = false
                    sheet = .remove
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .help("移除所有已生成的拼音快捷方式")
            }
            Button(pending ? "核对更改…" : "检查索引") { if pending { sheet = .sync } else { model.diagnose() } }
                .buttonStyle(.borderedProminent).controlSize(.large).disabled(!pending && r.installed.isEmpty)
        }.padding(.horizontal, 24).padding(.vertical, 14).background(.bar)
    }

    func confirmation(_ r: ShortcutReview, _ action: Action) -> some View {
        let s = r.summary
        let remove = action == .remove
        let title: String = {
            switch action {
            case .quit: return "放弃尚未保存的更改？"
            case .sync: return "同步快捷方式"
            case .remove: return "移除所有快捷方式"
            case .reload: return "放弃未保存的设置？"
            case .report: return "Spotlight 检查结果"
            }
        }()
        return VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold())
            if action == .quit {
                Text("选择“继续编辑”返回窗口。要保存更改，请点击“核对更改”，再选择“保存并同步”。")
                    .fixedSize(horizontal: false, vertical: true)
            } else if action == .report {
                if let report = model.report { IndexReport(report: report) }
            } else if action != .reload {
                Text(remove ? "将移除 \(r.installed.count) 个快捷方式，原应用不受任何影响。" : "更改适用于全部已选应用。原应用保持不变。")
                Text(RuntimeEnvironment.isAppSandboxed ? "macOS CoreSpotlight 系统索引（App Store 安全沙盒模式）" : r.directory.path)
                    .foregroundStyle(.secondary).textSelection(.enabled)
                ChangeList(review: r, removingAll: remove)
                if remove {
                    VStack(alignment: .leading, spacing: 5) {
                        Toggle("同时清除个人设置与自定义别名（彻底卸载无残留）", isOn: $purgeSettings)
                        Text(purgeSettings
                             ? "将一并清理 ~/.config/spotpinyin，移除后可直接把 SpotPinyin 拖入废纸篓。"
                             : "默认保留个人设置与自定义搜索词，方便日后重新同步。")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.top, 4)
                }
            }
            HStack {
                Spacer()
                Button(action == .report ? "完成" : action == .quit ? "继续编辑" : "取消") { sheet = nil; model.report = nil }.keyboardShortcut(.cancelAction)
                if action == .quit {
                    Button("放弃并退出", role: .destructive) {
                        discardAndQuit = true
                        sheet = nil
                    }
                } else if action == .reload {
                    Button("放弃并重新扫描") { sheet = nil; model.refresh() }
                } else if action != .report {
                    Button(remove ? (purgeSettings ? "彻底移除并清除设置" : "确认移除") : "保存并同步", role: remove ? .destructive : nil) {
                        let shouldPurge = remove && purgeSettings
                        sheet = nil
                        model.apply(r, remove: remove, purgeConfig: shouldPurge, delegate: delegate)
                    }.disabled(!remove && s.hasFailures)
                }
            }
        }.padding(24).frame(width: action == .report ? 670 : 510)
    }
}

struct AppIcon: View {
    let app: DiscoveredApp
    let size: CGFloat
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundleURL.path))
            .resizable().frame(width: size, height: size).accessibilityHidden(true)
    }
}

private struct SidebarRow: View {
    let app: DiscoveredApp
    let plan: AppAliasPlan?
    let conflict: Bool
    var body: some View {
        HStack(spacing: 9) {
            AppIcon(app: app, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(plan?.chineseName ?? app.effectiveChineseName ?? app.spotlightDisplayName).fontWeight(.medium)
                Text(plan?.suggestedTerms.prefix(2).joined(separator: "  ·  ") ?? "未选择")
                    .font(.caption).foregroundStyle(.secondary)
            }.lineLimit(1)
            Spacer(minLength: 0)
            if conflict {
                Image(systemName: "arrow.triangle.branch").foregroundStyle(.secondary).accessibilityLabel("存在重复搜索词")
            }
        }.padding(.vertical, 4)
    }
}
