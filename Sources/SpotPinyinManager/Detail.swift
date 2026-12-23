import SwiftUI
import SpotPinyinCore

struct Detail: View {
    let app: DiscoveredApp
    let review: ShortcutReview
    @ObservedObject var model: LibraryModel
    let query: String
    let keepSelected: () -> Void
    var id: String { app.bundleIdentifier }
    var plan: AppAliasPlan? { review.plans[id] }
    var entry: UserAppOverride { SyncEngine.lookupOverride(for: app, in: review.draft) ?? UserAppOverride() }
    var alias: String { model.inputs[id, default: ""].trimmingCharacters(in: .whitespacesAndNewlines) }

    func edit(_ change: (inout UserAppOverride) -> Void) {
        var draft = review.draft
        var value = entry
        change(&value)
        draft.appOverrides[id] = value == UserAppOverride() && review.saved.appOverrides[id] == nil ? nil : value
        if value.excluded != entry.excluded || plan == nil { keepSelected() }
        model.refresh(draft)
    }

    func prefer(_ term: String, owner: String?) {
        var draft = review.draft
        draft.preferredAliasOwners[term] = owner
        keepSelected()
        model.refresh(draft)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 21) {
            header
            Divider()
            assignments
            if let plan {
                SearchPreview(plan: plan, directory: review.directory, query: query)
                    .id(model.generation)
            } else {
                Label(entry.excluded ? "此应用已排除。打开“参与同步”可恢复。" : "添加一个中文名或简称，就可以用它搜索这个应用。", systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
            if app.effectiveChineseName == nil && ChineseIMESegmenter.needsEnglishIMEBridge(app.spotlightDisplayName) {
                Toggle("中文输入法下搜索英文名", isOn: Binding(
                    get: { entry.enableEnglishIME ?? review.draft.includeEnglishIMEApps },
                    set: { on in edit { $0.enableEnglishIME = on; if on { $0.excluded = false } } }
                ))
            }
            Divider()
            aliases
        }
    }

    var header: some View {
        let name = plan?.chineseName ?? app.effectiveChineseName ?? app.spotlightDisplayName
        return HStack(spacing: 14) {
            AppIcon(app: app, size: 68)
            VStack(alignment: .leading, spacing: 5) {
                Text(name).font(.system(size: 25, weight: .bold)).lineLimit(2)
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([app.bundleURL])
                } label: {
                    Label(app.bundleURL.lastPathComponent, systemImage: "folder")
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                }.buttonStyle(.plain).help("在访达中显示 \(app.bundleURL.path)")
            }
            Spacer()
            if plan != nil || entry.excluded {
                Toggle("参与同步", isOn: Binding(get: { !entry.excluded }, set: { on in edit { $0.excluded = !on } }))
                    .toggleStyle(.switch).fixedSize()
            }
        }
    }

    var assignments: some View {
        Group {
            ForEach(review.collisions.keys.sorted(), id: \.self) { term in
                if let owners = review.collisions[term], owners.contains(id) {
                    let names = owners.filter { $0 != id }.compactMap { review.plans[$0]?.chineseName }.joined(separator: "、")
                    HStack {
                        Label("“\(term)” 也匹配\(names)", systemImage: "arrow.triangle.branch")
                        Spacer()
                        Button("只分配给此应用") { prefer(term, owner: id) }
                    }.padding(12).background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            ForEach(review.draft.preferredAliasOwners.keys.sorted(), id: \.self) { term in
                if review.draft.preferredAliasOwners[term] == id {
                    HStack {
                        Label("已分配 “\(term)”", systemImage: "pin.fill")
                        Spacer()
                        Button("取消分配") { prefer(term, owner: nil) }
                    }
                }
            }
        }
    }

    var hint: String? {
        guard !alias.isEmpty else { return nil }
        if alias.contains("*") || alias.contains(where: \.isNewline) { return "请输入单个搜索词，不能包含通配符或换行。" }
        let names = entry.extraAliases + (plan?.searchTerms ?? []) + [app.spotlightDisplayName, app.filesystemName]
        if names.contains(where: { $0.caseInsensitiveCompare(alias) == .orderedSame }) { return "已有这个搜索词，无需重复添加。" }
        if let owner = review.draft.preferredAliasOwners[alias.lowercased()], owner != id, let other = review.plans[owner] {
            return "这个词已分配给\(other.chineseName)，请先取消分配。"
        }
        return nil
    }

    var aliases: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("自定义搜索词").font(.headline)
            HStack {
                TextField("添加常用简称或其他读音", text: Binding(get: { model.inputs[id] ?? "" }, set: { model.inputs[id] = $0 }))
                    .textFieldStyle(.roundedBorder).onSubmit { add() }
                Button("添加") { add() }.disabled(alias.isEmpty || hint != nil)
            }.controlSize(.large)
            if let hint { Text(hint).font(.callout).foregroundStyle(.secondary) }
            if !entry.extraAliases.isEmpty {
                TokenLayout {
                    ForEach(entry.extraAliases, id: \.self) { value in
                        HStack(spacing: 6) {
                            Text(value).lineLimit(1)
                            Button {
                                edit { $0.extraAliases.removeAll { $0 == value } }
                            } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain).accessibilityLabel("移除 \(value)")
                        }.padding(.horizontal, 10).padding(.vertical, 6).background(.quaternary, in: Capsule())
                    }
                }
            }
        }
    }

    private func add() {
        guard !alias.isEmpty, hint == nil, model.busy.isEmpty else { return }
        edit { $0.extraAliases.append(alias); $0.excluded = false }
        model.inputs[id] = ""
    }
}
