import SwiftUI
import SpotPinyinCore

struct ChangeList: View {
    let review: ShortcutReview
    let removingAll: Bool

    var body: some View {
        let summary = review.summary
        let removals = removingAll ? review.installed : summary.removedPaths
        VStack(alignment: .leading, spacing: 10) {
            if !removingAll {
                HStack(spacing: 18) {
                    Label("新增 \(summary.created.count)", systemImage: "plus.circle")
                    Label("更新 \(summary.updated.count)", systemImage: "arrow.clockwise")
                    Label("移除 \(removals.count)", systemImage: "minus.circle")
                        .foregroundStyle(removals.isEmpty ? Color.primary : .red)
                }.font(.headline)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    if !removingAll {
                        ForEach(summary.failed, id: \.path) { Text($0.reason).foregroundStyle(.red) }
                        ForEach(settings, id: \.self) { Text($0).foregroundStyle(.secondary) }
                    }
                    ForEach(removals, id: \.self) { path in
                        Label("移除  " + URL(fileURLWithPath: path).lastPathComponent, systemImage: "minus.circle")
                            .foregroundStyle(.red).help(path)
                    }
                    if !removingAll {
                        ForEach(summary.duplicateDisplayNames, id: \.self) { Text("与原应用同名  " + $0).foregroundStyle(.orange) }
                        rows(summary.created, label: "新增")
                        rows(summary.updated, label: "更新")
                    }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 278).background(.background, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    func rows(_ plans: [AppAliasPlan], label: String) -> some View {
        ForEach(plans, id: \.proxyBundleName) { plan in
            HStack(spacing: 9) {
                AppIcon(app: plan.app, size: 26)
                Text(plan.chineseName).lineLimit(1)
                Spacer()
                Text(plan.suggestedTerms.prefix(2).joined(separator: "  ·  ")).lineLimit(1).foregroundStyle(.secondary)
                Text(label).font(.caption).foregroundStyle(.secondary)
            }.help(plan.app.bundleURL.path)
        }
    }

    private var settings: [String] {
        let before = review.saved
        let after = review.draft
        var result = [String]()
        if before.includeSystemApps != after.includeSystemApps {
            result.append(after.includeSystemApps ? "包含系统应用" : "排除系统应用")
        }
        for term in Set(before.preferredAliasOwners.keys).union(after.preferredAliasOwners.keys).sorted()
            where before.preferredAliasOwners[term] != after.preferredAliasOwners[term] {
            if let id = after.preferredAliasOwners[term] {
                result.append("将 “\(term)” 分配给 " + (review.plans[id]?.chineseName ?? id))
            } else { result.append("取消 “\(term)” 的分配") }
        }
        for id in Set(before.appOverrides.keys).union(after.appOverrides.keys).sorted()
            where before.appOverrides[id] != after.appOverrides[id] {
            let old = before.appOverrides[id] ?? UserAppOverride()
            let new = after.appOverrides[id] ?? UserAppOverride()
            let name = review.plans[id]?.chineseName ?? review.apps.first { $0.bundleIdentifier == id }?.spotlightDisplayName ?? id
            if old.excluded != new.excluded { result.append((new.excluded ? "排除 " : "重新加入 ") + name) }
            if old.enableEnglishIME != new.enableEnglishIME {
                result.append(name + ((new.enableEnglishIME ?? after.includeEnglishIMEApps) ? " 开启输入法支持" : " 关闭输入法支持"))
            }
            for value in new.extraAliases where !old.extraAliases.contains(value) { result.append(name + " 添加搜索词 “\(value)”") }
            for value in old.extraAliases where !new.extraAliases.contains(value) { result.append(name + " 移除搜索词 “\(value)”") }
        }
        return result
    }
}
