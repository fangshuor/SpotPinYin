import CoreSpotlight
import SwiftUI
import SpotPinyinCore

struct SearchPreview: View {
    let plan: AppAliasPlan
    let directory: URL
    let query: String
    var suggestion: String {
        plan.suggestedTerms.first { $0.caseInsensitiveCompare(query) == .orderedSame }
            ?? plan.suggestedTerms.first ?? ""
    }
    @State private var term = ""
    @State private var status: DoctorCheckItem.Status?
    @State private var checking = false
    @State private var expanded = false
    @State private var request = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Spotlight 搜索").font(.headline)
                Spacer()
                Text("⌘  空格").font(.callout.weight(.medium)).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.secondary)
                TextField("输入搜索词", text: $term).font(.system(size: 21, weight: .medium, design: .rounded))
                    .textFieldStyle(.plain)
                    .onSubmit { verify(term) }
                if checking { ProgressView().controlSize(.small) }
                Button("检查索引") { verify(term) }.disabled(checking || term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(.horizontal, 14).frame(height: 52)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(.separator.opacity(0.45)))
                .shadow(color: .black.opacity(0.045), radius: 5, y: 2)
            let terms = plan.suggestedTerms
            TokenLayout {
                ForEach(expanded ? terms : Array(terms.prefix(5)), id: \.self) { value in
                    Button { term = value; verify(value) } label: {
                        Text(value).lineLimit(1).padding(.horizontal, 10).padding(.vertical, 5)
                            .foregroundStyle(term == value ? Color.accentColor : .primary)
                            .background(term == value ? Color.accentColor.opacity(0.13) : Color.secondary.opacity(0.09), in: Capsule())
                    }.buttonStyle(.plain).help("检查 “\(value)” 是否命中此快捷方式")
                }
                if terms.count > 5 {
                    Button(expanded ? "收起" : "另 \(terms.count - 5) 个") { expanded.toggle() }
                        .buttonStyle(.link).padding(.vertical, 4)
                }
            }
            Group {
                switch status {
                case .pass: Label("Spotlight 已找到此快捷方式", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .warn: Label("当前索引未命中。刚同步时请稍后重试。", systemImage: "clock").foregroundStyle(.orange)
                case .unavailable: Label("无法查询索引，请检查 Spotlight 设置或更换搜索词。", systemImage: "exclamationmark.circle")
                case .skip: Label("还没有对应的快捷方式，请先同步。", systemImage: "arrow.triangle.2.circlepath")
                default: Text("点选搜索词检查本机索引。中文输入法显示候选词时，可能需要按两次回车。")
                }
            }.foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { term = suggestion }
        .onChange(of: query) { _ in term = suggestion }
        .onChange(of: term) { value in
            if value != tested { invalidate() }
        }
        .onChange(of: plan.fingerprint) { _ in
            invalidate()
            term = suggestion
        }
    }

    @State private var tested = ""
    private func invalidate() {
        request = UUID()
        status = nil
        checking = false
    }

    private func verify(_ value: String) {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        invalidate()
        tested = value
        let ticket = request
        checking = true
        let url = directory.appendingPathComponent(plan.proxyBundleName + ".app")
        let target = plan.app.bundleIdentifier
        Task {
            let result = await Task.detached { [directory] () -> DoctorCheckItem.Status in
                if RuntimeEnvironment.isAppSandboxed {
                    guard CSSearchableIndex.isIndexingAvailable() else { return .unavailable }
                    guard let manifest = try? ConfigStore().loadManifest(outputDirectory: directory),
                          let record = manifest.proxies[target] else { return .skip }
                    let lower = key.lowercased()
                    let all = [record.chineseName, record.proxyBundleName] + record.alternateNames
                    return all.contains(where: { $0.lowercased().hasPrefix(lower) }) ? .pass : .warn
                }
                let info = ProxyGenerator.inspectBundle(at: url)
                guard info.isManaged, info.targetBundleIdentifier == target else { return .skip }
                return DoctorService.matchStatus(keyword: key, expectedPath: url.path, directory: directory)
            }.value
            guard ticket == request else { return }
            status = result
            checking = false
        }
    }
}

/// Wrap search terms at their intrinsic width, including when a window is resized.
struct TokenLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width + 7 }
        return CGSize(width: width, height: arrange(subviews, width: width, origin: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = arrange(subviews, width: bounds.width, origin: bounds.origin)
    }

    private func arrange(_ views: Subviews, width: CGFloat, origin: CGPoint?) -> CGFloat {
        var x = CGFloat.zero, y = CGFloat.zero, height = CGFloat.zero
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += height + 7; height = 0 }
            if let origin {
                view.place(at: CGPoint(x: origin.x + x, y: origin.y + y),
                           proposal: ProposedViewSize(width: min(width, size.width), height: size.height))
            }
            height = max(height, size.height)
            x += size.width + 7
        }
        return y + height
    }
}
