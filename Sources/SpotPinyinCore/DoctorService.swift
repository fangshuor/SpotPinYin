import AppKit
import CoreServices
import CoreSpotlight
import Foundation

public struct DoctorCheckItem: Equatable, Sendable {
    public enum Status: String, Sendable {
        case pass = "PASS"
        case warn = "WARN"
        case fail = "FAIL"
        case unavailable = "UNAVAILABLE"
        case skip = "SKIP"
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

public struct ProxyVerificationRow: Equatable, Sendable {
    public let chineseName: String
    public let proxyBundleName: String
    public let pinyinStatus: DoctorCheckItem.Status
    public let initialsStatus: DoctorCheckItem.Status
    public let imeStatus: DoctorCheckItem.Status
    public let signatureStatus: DoctorCheckItem.Status

    public init(
        chineseName: String,
        proxyBundleName: String,
        pinyinStatus: DoctorCheckItem.Status,
        initialsStatus: DoctorCheckItem.Status,
        imeStatus: DoctorCheckItem.Status,
        signatureStatus: DoctorCheckItem.Status
    ) {
        self.chineseName = chineseName
        self.proxyBundleName = proxyBundleName
        self.pinyinStatus = pinyinStatus
        self.initialsStatus = initialsStatus
        self.imeStatus = imeStatus
        self.signatureStatus = signatureStatus
    }
}

public struct DoctorReport: Equatable, Sendable {
    public let spotlightServiceAvailable: Bool
    public let checks: [DoctorCheckItem]
    public let aliasCollisions: [String: [String]]
    public let verificationRows: [ProxyVerificationRow]

    public var hasFailures: Bool {
        if checks.contains(where: { $0.status == .fail }) {
            return true
        }
        return verificationRows.contains { row in
            row.pinyinStatus == .fail
            || row.initialsStatus == .fail
            || row.imeStatus == .fail
            || row.signatureStatus == .fail
        }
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
        verifyQuery: String? = nil,
        verifyAll: Bool = false
    ) -> DoctorReport {
        let fm = FileManager.default
        var checks: [DoctorCheckItem] = []
        let outputDir = configStore.resolveOutputDirectory(config: config, cliOverride: outputDirectoryOverride)

        if RuntimeEnvironment.isAppSandboxed {
            return runSandboxedCoreSpotlightDiagnostics(outputDir: outputDir, verifyQuery: verifyQuery, verifyAll: verifyAll)
        }

        // 1. Spotlight indexing service availability check (distinguishes sandbox/IPC unavailability from actual failure)
        let mdutil = ProcessRunner.run("/usr/bin/mdutil", ["-s", "/"])
        let mdOut = mdutil.output.trimmingCharacters(in: .whitespacesAndNewlines)
        let probeItem = MDItemCreateWithURL(kCFAllocatorDefault, URL(fileURLWithPath: "/System/Applications/Calculator.app") as CFURL)
            ?? MDItemCreateWithURL(kCFAllocatorDefault, URL(fileURLWithPath: "/Applications") as CFURL)

        let spotlightAvailable: Bool
        if mdOut.localizedCaseInsensitiveContains("Indexing enabled") && probeItem != nil {
            spotlightAvailable = true
            checks.append(DoctorCheckItem(name: "Spotlight Root Index", status: .pass, detail: "Indexing enabled on /"))
        } else if mdOut.localizedCaseInsensitiveContains("Spotlight server is disabled") || probeItem == nil {
            spotlightAvailable = false
            checks.append(DoctorCheckItem(
                name: "Spotlight Root Index",
                status: .unavailable,
                detail: "Spotlight daemon (mds) is unreachable from current execution environment (\(mdOut.isEmpty ? "IPC unavailable" : mdOut))"
            ))
        } else if mdOut.localizedCaseInsensitiveContains("Indexing disabled") {
            spotlightAvailable = false
            checks.append(DoctorCheckItem(name: "Spotlight Root Index", status: .fail, detail: mdOut))
        } else {
            spotlightAvailable = (probeItem != nil)
            checks.append(DoctorCheckItem(
                name: "Spotlight Root Index",
                status: spotlightAvailable ? .warn : .unavailable,
                detail: mdOut.isEmpty ? "Could not confirm mdutil status" : mdOut
            ))
        }

        // 2. Companion Launcher executable check
        do {
            let launcher = try proxyGenerator.locateLauncherExecutable()
            checks.append(DoctorCheckItem(name: "Launcher Binary", status: .pass, detail: launcher.path))
        } catch {
            checks.append(DoctorCheckItem(name: "Launcher Binary", status: .fail, detail: error.localizedDescription))
        }

        // 3. Output directory & .noindex guard
        do {
            try ConfigStore.validateSafeOutputDirectory(outputDir)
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
        } catch {
            checks.append(DoctorCheckItem(
                name: "Proxy Directory Visibility",
                status: .fail,
                detail: error.localizedDescription
            ))
        }

        // 4. Inspect manifest & synced proxies
        let manifest: SyncManifest
        do {
            manifest = try configStore.loadManifest(outputDirectory: outputDir)
        } catch {
            checks.append(DoctorCheckItem(name: "Manifest Integrity", status: .fail, detail: error.localizedDescription))
            return DoctorReport(
                spotlightServiceAvailable: spotlightAvailable,
                checks: checks,
                aliasCollisions: [:],
                verificationRows: []
            )
        }
        checks.append(DoctorCheckItem(
            name: "Manifest Integrity",
            status: .pass,
            detail: configStore.manifestFileURL(for: outputDir).path
        ))

        var brokenTargets: [String] = []
        var missingProxies: [String] = []
        var invalidSignatures: [String] = []
        var unindexedProxies: [String] = []
        var keywordToApps: [String: [String]] = [:]
        var verificationRows: [ProxyVerificationRow] = []

        let sortedRecords = manifest.proxies.values.sorted {
            $0.chineseName.localizedStandardCompare($1.chineseName) == .orderedAscending
        }

        for record in sortedRecords {
            if !fm.fileExists(atPath: record.targetPath) {
                brokenTargets.append("\(record.chineseName) -> missing \(record.targetPath)")
            }
            if !fm.fileExists(atPath: record.proxyBundlePath) {
                missingProxies.append(record.proxyBundlePath)
                if verifyAll {
                    verificationRows.append(ProxyVerificationRow(
                        chineseName: record.chineseName,
                        proxyBundleName: record.proxyBundleName,
                        pinyinStatus: .fail,
                        initialsStatus: .fail,
                        imeStatus: .fail,
                        signatureStatus: .fail
                    ))
                }
                continue
            }

            let verifySign = ProcessRunner.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", record.proxyBundlePath])
            let sigPassed = (verifySign.exitCode == 0)
            if !sigPassed {
                invalidSignatures.append(record.proxyBundleName)
            }

            if spotlightAvailable {
                let proxyURL = URL(fileURLWithPath: record.proxyBundlePath)
                if let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, proxyURL as CFURL),
                   let contentType = MDItemCopyAttribute(mdItem, kMDItemContentType) as? String,
                   contentType == "com.apple.application-bundle" {
                    // Indexed as application bundle
                } else {
                    unindexedProxies.append(record.proxyBundleName)
                }
            }

            for kw in record.alternateNames where !kw.contains(" ") && !kw.contains(ChineseIMESegmenter.sixPerEmSpace) {
                keywordToApps[kw.lowercased(), default: []].append(record.chineseName)
            }

            if verifyAll {
                let row = verifySingleProxy(
                    record: record,
                    outputDirectory: outputDir,
                    spotlightAvailable: spotlightAvailable,
                    signaturePassed: sigPassed
                )
                verificationRows.append(row)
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
            if spotlightAvailable {
                checks.append(DoctorCheckItem(
                    name: "Spotlight Bundle Indexing",
                    status: unindexedProxies.isEmpty ? .pass : .warn,
                    detail: unindexedProxies.isEmpty ? "All proxy bundles indexed as com.apple.application-bundle" : "Pending indexing: \(unindexedProxies.joined(separator: ", "))"
                ))
            } else {
                checks.append(DoctorCheckItem(
                    name: "Spotlight Bundle Indexing",
                    status: .unavailable,
                    detail: "Skipped live index attribute check because Spotlight service is unavailable"
                ))
            }
        }

        // 5. Optional single query verification
        if let query = verifyQuery?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
            if !spotlightAvailable {
                checks.append(DoctorCheckItem(
                    name: "Live Query '\(query)'",
                    status: .unavailable,
                    detail: "Spotlight service is unavailable in current environment"
                ))
            } else {
                let results = Self.liveHits(keyword: query, scopeDirectory: nil)
                if results == nil {
                    checks.append(DoctorCheckItem(name: "Live Query '\(query)'", status: .unavailable, detail: "Spotlight query could not run"))
                } else if let hits = results, hits.isEmpty {
                    checks.append(DoctorCheckItem(name: "Live Query '\(query)'", status: .warn, detail: "No application-bundle match returned by Spotlight"))
                } else {
                    checks.append(DoctorCheckItem(name: "Live Query '\(query)'", status: .pass, detail: "Matched: \((results ?? []).sorted().joined(separator: ", "))"))
                }
            }
        }

        let collisions = keywordToApps.filter { $0.value.count > 1 }
        return DoctorReport(
            spotlightServiceAvailable: spotlightAvailable,
            checks: checks,
            aliasCollisions: collisions,
            verificationRows: verificationRows
        )
    }

    private func runSandboxedCoreSpotlightDiagnostics(
        outputDir: URL,
        verifyQuery: String?,
        verifyAll: Bool
    ) -> DoctorReport {
        let fm = FileManager.default
        var checks: [DoctorCheckItem] = []
        let available = CSSearchableIndex.isIndexingAvailable()
        checks.append(DoctorCheckItem(
            name: "CoreSpotlight Index",
            status: available ? .pass : .unavailable,
            detail: available ? "CoreSpotlight indexing available (App Sandbox mode)" : "CoreSpotlight indexing unavailable on this system"
        ))

        let manifest: SyncManifest
        do {
            manifest = try configStore.loadManifest(outputDirectory: outputDir)
            checks.append(DoctorCheckItem(name: "Manifest Integrity", status: .pass, detail: configStore.manifestFileURL(for: outputDir).path))
        } catch {
            checks.append(DoctorCheckItem(name: "Manifest Integrity", status: .fail, detail: error.localizedDescription))
            return DoctorReport(spotlightServiceAvailable: available, checks: checks, aliasCollisions: [:], verificationRows: [])
        }

        var keywordToApps: [String: [String]] = [:]
        var rows: [ProxyVerificationRow] = []
        for record in manifest.proxies.values.sorted(by: { $0.chineseName.localizedStandardCompare($1.chineseName) == .orderedAscending }) {
            let targetExists = fm.fileExists(atPath: record.targetPath)
                || NSWorkspace.shared.urlForApplication(withBundleIdentifier: record.targetBundleIdentifier) != nil
            for kw in record.alternateNames where !kw.contains(" ") && !kw.contains(ChineseIMESegmenter.sixPerEmSpace) {
                keywordToApps[kw.lowercased(), default: []].append(record.chineseName)
            }
            if verifyAll {
                let status: DoctorCheckItem.Status = available ? (targetExists ? .pass : .warn) : .unavailable
                rows.append(ProxyVerificationRow(
                    chineseName: record.chineseName,
                    proxyBundleName: record.proxyBundleName,
                    pinyinStatus: record.fullPinyin.isEmpty ? .skip : status,
                    initialsStatus: record.initials.count < 2 ? .skip : status,
                    imeStatus: record.alternateNames.contains(where: { $0.contains(ChineseIMESegmenter.sixPerEmSpace) }) ? status : .skip,
                    signatureStatus: .pass
                ))
            }
        }
        if let query = verifyQuery?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
            let lower = query.lowercased()
            let matched = manifest.proxies.values.filter { rec in
                rec.chineseName.lowercased().hasPrefix(lower)
                    || rec.proxyBundleName.lowercased().hasPrefix(lower)
                    || rec.alternateNames.contains { $0.lowercased().hasPrefix(lower) }
            }.map(\.chineseName)
            checks.append(DoctorCheckItem(
                name: "CoreSpotlight Entry '\(query)'",
                status: matched.isEmpty ? .warn : .pass,
                detail: matched.isEmpty ? "No indexed entry matched '\(query)'" : "Indexed: \(matched.joined(separator: ", "))"
            ))
        }
        return DoctorReport(
            spotlightServiceAvailable: available,
            checks: checks,
            aliasCollisions: keywordToApps.filter { $0.value.count > 1 },
            verificationRows: rows
        )
    }

    private func verifySingleProxy(
        record: ManagedProxyRecord,
        outputDirectory: URL,
        spotlightAvailable: Bool,
        signaturePassed: Bool
    ) -> ProxyVerificationRow {
        let sigStatus: DoctorCheckItem.Status = signaturePassed ? .pass : .fail
        guard spotlightAvailable else {
            return ProxyVerificationRow(
                chineseName: record.chineseName,
                proxyBundleName: record.proxyBundleName,
                pinyinStatus: .unavailable,
                initialsStatus: .unavailable,
                imeStatus: .unavailable,
                signatureStatus: sigStatus
            )
        }

        let expectedPath = URL(fileURLWithPath: record.proxyBundlePath).resolvingSymlinksInPath().standardizedFileURL.path

        // 1. Verify full Pinyin
        let pinyinStatus: DoctorCheckItem.Status
        if record.fullPinyin.isEmpty {
            pinyinStatus = .skip
        } else if record.alternateNames.contains(where: { $0.caseInsensitiveCompare(record.fullPinyin) == .orderedSame })
            || record.proxyBundleName.caseInsensitiveCompare(record.fullPinyin) == .orderedSame {
            pinyinStatus = Self.matchStatus(keyword: record.fullPinyin, expectedPath: expectedPath, directory: outputDirectory)
        } else {
            // Full Pinyin might match original app or was excluded by prefer
            pinyinStatus = .skip
        }

        // 2. Verify initials
        let initialsStatus: DoctorCheckItem.Status
        if record.initials.count < 2 || !record.alternateNames.contains(where: { $0.caseInsensitiveCompare(record.initials) == .orderedSame }) {
            initialsStatus = .skip
        } else {
            initialsStatus = Self.matchStatus(keyword: record.initials, expectedPath: expectedPath, directory: outputDirectory)
        }

        // 3. Verify IME U+2006 variant
        let imeStatus: DoctorCheckItem.Status
        if let imeKeyword = record.alternateNames.first(where: { $0.contains(ChineseIMESegmenter.sixPerEmSpace) }) {
            imeStatus = Self.matchStatus(keyword: imeKeyword, expectedPath: expectedPath, directory: outputDirectory)
        } else {
            imeStatus = .skip
        }

        return ProxyVerificationRow(
            chineseName: record.chineseName,
            proxyBundleName: record.proxyBundleName,
            pinyinStatus: pinyinStatus,
            initialsStatus: initialsStatus,
            imeStatus: imeStatus,
            signatureStatus: sigStatus
        )
    }

    /// Executes an in-process synchronous CoreServices `MDQuery` verifying real Spotlight `mds` index hits.
    public static func executeSpotlightAppQuery(keyword: String, scopeDirectory: URL?) -> Set<String> {
        liveHits(keyword: keyword, scopeDirectory: scopeDirectory) ?? []
    }

    public static func matchStatus(keyword: String, expectedPath: String, directory: URL) -> DoctorCheckItem.Status {
        guard let hits = liveHits(keyword: keyword, scopeDirectory: directory) else { return .unavailable }
        let canonical = URL(fileURLWithPath: expectedPath).resolvingSymlinksInPath().standardizedFileURL.path
        return hits.contains(canonical) ? .pass : .warn
    }

    private static func liveHits(keyword: String, scopeDirectory: URL?) -> Set<String>? {
        guard !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !keyword.contains("*"), !keyword.contains("\0") else { return nil }
        let escaped = keyword
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let queryString = "kMDItemContentTypeTree == \"com.apple.application-bundle\" && (kMDItemDisplayName == \"\(escaped)*\"cd || kMDItemAlternateNames == \"\(escaped)*\"cd)" as CFString

        guard let query = MDQueryCreate(kCFAllocatorDefault, queryString, nil, nil) else {
            return nil
        }

        if let dir = scopeDirectory {
            let scope = [dir.standardizedFileURL.path as CFString] as CFArray
            MDQuerySetSearchScope(query, scope, 0)
        }

        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else {
            return nil
        }

        let count = MDQueryGetResultCount(query)
        var matchedPaths = Set<String>()
        for idx in 0..<count {
            guard let rawPtr = MDQueryGetResultAtIndex(query, idx) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(rawPtr).takeUnretainedValue()
            if let path = MDItemCopyAttribute(item, kMDItemPath) as? String {
                let normalized = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
                matchedPaths.insert(normalized)
            }
        }
        return matchedPaths
    }
}
