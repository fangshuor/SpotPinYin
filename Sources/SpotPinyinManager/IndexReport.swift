import SwiftUI
import SpotPinyinCore

struct IndexReport: View {
    let report: DoctorReport
    typealias Status = DoctorCheckItem.Status
    @State private var issuesOnly = false
    private var issues: [ProxyVerificationRow] {
        rows.filter { row in
            [row.pinyinStatus, row.initialsStatus, row.imeStatus, row.signatureStatus]
                .contains { $0 != .pass && $0 != .skip }
        }
    }
    private var rows: [ProxyVerificationRow] { report.verificationRows }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !report.spotlightServiceAvailable {
                Label("当前无法查询 Spotlight，请检查系统的索引设置。", systemImage: "exclamationmark.triangle")
            } else if rows.isEmpty {
                Text("没有可检查的快捷方式，请先同步。")
            } else {
                let statuses = rows.flatMap { [$0.pinyinStatus, $0.initialsStatus, $0.imeStatus, $0.signatureStatus] }
                let checked = statuses.filter { $0 != .skip && $0 != .unavailable }.count
                let passed = statuses.filter { $0 == .pass }.count
                Text("\(rows.count) 个快捷方式 · \(passed) / \(checked) 项通过 · 跳过 \(statuses.filter { $0 == .skip }.count) 项 · 不可用 \(statuses.filter { $0 == .unavailable }.count) 项")
                    .font(.headline)
            }
            Text("每个应用抽查一个输入法分词。索引命中不保证搜索排名。刚同步的应用可能需要稍等片刻。")
                .foregroundStyle(.secondary)
            if !issues.isEmpty {
                Toggle("仅显示需要检查的应用（\(issues.count)）", isOn: $issuesOnly)
            }
            ScrollView {
                VStack(alignment: .leading) {
                    ForEach(report.checks.filter { $0.status == .fail || $0.status == .warn }, id: \.name) {
                        Text($0.detail).textSelection(.enabled)
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 26, verticalSpacing: 9) {
                    GridRow {
                        Text("应用").frame(maxWidth: .infinity, alignment: .leading)
                        Text("全拼"); Text("首字母"); Text("输入法"); Text("签名")
                    }.font(.headline)
                    Divider()
                    ForEach(issuesOnly ? issues : rows, id: \.proxyBundleName) { row in
                        GridRow {
                            Text(row.chineseName).help(row.proxyBundleName + ".app")
                            badge(row.pinyinStatus)
                            badge(row.initialsStatus)
                            badge(row.imeStatus)
                            badge(row.signatureStatus)
                        }
                    }
                }
            }.frame(height: 300)
        }
    }

    @ViewBuilder func badge(_ status: Status) -> some View {
        switch status {
        case .pass: Text("通过").foregroundStyle(.green)
        case .warn: Text("未命中").foregroundStyle(.orange)
        case .fail: Text("失败").foregroundStyle(.red)
        case .unavailable: Text("不可用").foregroundStyle(.secondary)
        case .skip: Text("跳过").foregroundStyle(.secondary)
        }
    }
}
