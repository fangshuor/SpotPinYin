import Foundation

public struct DoctorCheckItem: Equatable, Sendable {
    public enum Status: String, Sendable {
        case pass = "PASS"
        case warn = "WARN"
        case fail = "FAIL"
    }

    public let name: String
    public let status: Status
    public let detail: String

    public init(name: String, status: Status, detail: String) {
        self.name = name
        self.status = status
        self.detail = detail
    }
}

public struct DoctorReport: Equatable, Sendable {
    public let checks: [DoctorCheckItem]
    public let aliasCollisions: [String: [String]]

    public var hasFailures: Bool {
        checks.contains { $0.status == .fail }
    }
}

public struct DoctorService: Sendable {
    public let configStore: ConfigStore
    public let proxyGenerator: ProxyGenerator

    public init(
        configStore: ConfigStore = ConfigStore(),
        proxyGenerator: ProxyGenerator = ProxyGenerator()
    ) {
        self.configStore = configStore
        self.proxyGenerator = proxyGenerator
    }

    public func runDiagnostics(
        config: UserConfig,
        outputDirectoryOverride: String? = nil,
        verifyQuery: String? = nil
    ) -> DoctorReport {
        let fm = FileManager.default
        var checks: [DoctorCheckItem] = []
        let outputDir = configStore.resolveOutputDirectory(config: config, cliOverride: outputDirectoryOverride)

        // 1. Spotlight indexing status
        let mdutil = ProcessRunner.run("/usr/bin/mdutil", ["-s", "/"])
        let mdOut = mdutil.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if mdOut.localizedCaseInsensitiveContains("Indexing enabled") {
            checks.append(DoctorCheckItem(name: "Spotlight Root Index", status: .pass, detail: "Indexing enabled on /"))
        } else if mdOut.localizedCaseInsensitiveContains("disabled") {
            checks.append(DoctorCheckItem(name: "Spotlight Root Index", status: .fail, detail: mdOut))
        } else {
            checks.append(DoctorCheckItem(name: "Spotlight Root Index", status: .warn, detail: mdOut.isEmpty ? "Could not query mdutil status" : mdOut))
        }

        // 2. Companion Launcher executable check
        do {
            let launcher = try proxyGenerator.locateLauncherExecutable()
            checks.append(DoctorCheckItem(name: "Launcher Binary", status: .pass, detail: launcher.path))
        } catch {
            checks.append(DoctorCheckItem(name: "Launcher Binary", status: .fail, detail: error.localizedDescription))
        }

        // 3. Output directory & .noindex guard
        if outputDir.path.contains(".noindex") || outputDir.lastPathComponent.hasPrefix(".") {
            checks.append(DoctorCheckItem(
                name: "Proxy Directory Visibility",
                status: .fail,
                detail: "\(outputDir.path) is hidden or marked .noindex; Spotlight will not index it."
            ))
        } else if fm.fileExists(atPath: outputDir.path) {
            let noIndexMarker = outputDir.appendingPathComponent(".metadata_never_index")
            if fm.fileExists(atPath: noIndexMarker.path) {
                checks.append(DoctorCheckItem(
                    name: "Proxy Directory Visibility",
                    status: .fail,
                    detail: ".metadata_never_index exists inside \(outputDir.path)"
                ))
            } else {
                checks.append(DoctorCheckItem(
                    name: "Proxy Directory Visibility",
                    status: .pass,
                    detail: "\(outputDir.path) is visible to Spotlight"
                ))
            }
        } else {
            checks.append(DoctorCheckItem(
                name: "Proxy Directory Visibility",
                status: .warn,
                detail: "\(outputDir.path) has not been created yet (run `spotpinyin sync`)"
            ))
        }

        // 4. Inspect synced proxies: code signatures, orphaned targets, Spotlight metadata, and alias collisions
        let manifest = configStore.loadManifest(outputDirectory: outputDir)
        var brokenTargets: [String] = []
        var missingProxies: [String] = []
        var invalidSignatures: [String] = []
        var unindexedProxies: [String] = []
        var keywordToApps: [String: [String]] = [:]

        for (_, record) in manifest.proxies.sorted(by: { $0.value.chineseName < $1.value.chineseName }) {
            if !fm.fileExists(atPath: record.targetPath) {
                brokenTargets.append("\(record.chineseName) -> missing \(record.targetPath)")
            }
            if !fm.fileExists(atPath: record.proxyBundlePath) {
                missingProxies.append(record.proxyBundlePath)
                continue
            }

            let verifySign = ProcessRunner.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", record.proxyBundlePath])
            if verifySign.exitCode != 0 {
                invalidSignatures.append(record.proxyBundleName)
            }

            let mdls = ProcessRunner.run("/usr/bin/mdls", ["-name", "kMDItemContentType", "-name", "kMDItemAlternateNames", record.proxyBundlePath])
            if !mdls.output.contains("com.apple.application-bundle") {
                unindexedProxies.append(record.proxyBundleName)
            }

            for kw in record.alternateNames {
                keywordToApps[kw.lowercased(), default: []].append(record.chineseName)
            }
        }

        if manifest.proxies.isEmpty {
            checks.append(DoctorCheckItem(name: "Managed Proxies", status: .warn, detail: "0 synced proxies recorded in manifest"))
        } else {
            checks.append(DoctorCheckItem(
                name: "Managed Proxies",
                status: missingProxies.isEmpty ? .pass : .warn,
                detail: "\(manifest.proxies.count) tracked (\(missingProxies.count) missing on disk)"
            ))
            checks.append(DoctorCheckItem(
                name: "Target Applications",
                status: brokenTargets.isEmpty ? .pass : .warn,
                detail: brokenTargets.isEmpty ? "All target applications exist" : "Orphaned: \(brokenTargets.joined(separator: "; ")) (run `spotpinyin clean`)"
            ))
            checks.append(DoctorCheckItem(
                name: "Code Signatures",
                status: invalidSignatures.isEmpty ? .pass : .fail,
                detail: invalidSignatures.isEmpty ? "All proxy bundles pass codesign verification" : "Invalid signatures: \(invalidSignatures.joined(separator: ", "))"
            ))
            checks.append(DoctorCheckItem(
                name: "Spotlight Bundle Indexing",
                status: unindexedProxies.isEmpty ? .pass : .warn,
                detail: unindexedProxies.isEmpty ? "All proxy bundles indexed as com.apple.application-bundle" : "Pending indexing: \(unindexedProxies.joined(separator: ", "))"
            ))
        }

        // 5. Optional live query verification via mdfind
        if let query = verifyQuery?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
            let pred = "kMDItemContentTypeTree == 'com.apple.application-bundle' && (kMDItemDisplayName == '\(query)*'cd || kMDItemAlternateNames == '\(query)*'cd)"
            let mdfind = ProcessRunner.run("/usr/bin/mdfind", [pred])
            let hits = mdfind.output
                .split(separator: "\n")
                .map(String.init)
                .filter { !$0.contains("[UserQueryParser]") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if hits.isEmpty {
                checks.append(DoctorCheckItem(name: "Live Query '\(query)'", status: .warn, detail: "No application-bundle match returned by mdfind"))
            } else {
                checks.append(DoctorCheckItem(name: "Live Query '\(query)'", status: .pass, detail: "Matched: \(hits.joined(separator: ", "))"))
            }
        }

        let collisions = keywordToApps.filter { $0.value.count > 1 }
        return DoctorReport(checks: checks, aliasCollisions: collisions)
    }
}
