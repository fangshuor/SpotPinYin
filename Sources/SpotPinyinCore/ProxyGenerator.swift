import Foundation
import CoreServices

public enum ProxyGeneratorError: LocalizedError, Equatable {
    case launcherExecutableNotFound(searchedPaths: [String])
    case unmanagedBundleConflict(path: String)
    case symlinkConflict(path: String)
    case pathOutsideOutputDirectory(path: String, outputDirectory: String)
    case targetMismatchOnExistingProxy(path: String, existingTarget: String, plannedTarget: String)
    case codeSignFailed(bundlePath: String, output: String)
    case atomicSwapFailed(bundlePath: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .launcherExecutableNotFound(let paths):
            return "SpotPinyinLauncher executable not found. Searched: \(paths.joined(separator: ", "))"
        case .unmanagedBundleConflict(let path):
            return "Refusing to overwrite non-SpotPinyin application at \(path)."
        case .symlinkConflict(let path):
            return "Refusing to overwrite or traverse symbolic link at \(path)."
        case .pathOutsideOutputDirectory(let path, let outDir):
            return "Refusing to write bundle '\(path)' outside managed directory '\(outDir)'."
        case .targetMismatchOnExistingProxy(let path, let existing, let planned):
            return "Existing proxy at \(path) targets '\(existing)', not '\(planned)'."
        case .codeSignFailed(let path, let output):
            return "Failed to ad-hoc codesign proxy bundle at \(path): \(output)"
        case .atomicSwapFailed(let path, let reason):
            return "Failed to atomically replace proxy bundle at \(path): \(reason)"
        }
    }
}

public struct ManagedBundleInspection: Equatable, Sendable {
    public let isManaged: Bool
    public let proxyBundleIdentifier: String?
    public let targetBundleIdentifier: String?
    public let targetPath: String?
}

public struct ProxyGenerator: Sendable {
    public static let launcherBinaryName = "SpotPinyinLauncher"
    public let explicitLauncherURL: URL?
    public let codesignExecutable: String

    public init(
        explicitLauncherURL: URL? = nil,
        codesignExecutable: String = "/usr/bin/codesign"
    ) {
        self.explicitLauncherURL = explicitLauncherURL
        self.codesignExecutable = codesignExecutable
    }

    /// Locates the companion `SpotPinyinLauncher` Mach-O binary next to `spotpinyin`,
    /// inside Homebrew `../libexec`, or in SwiftPM `.build/` directories.
    public func locateLauncherExecutable() throws -> URL {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let explicit = explicitLauncherURL {
            candidates.append(explicit)
        } else {
            let arg0 = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
            let resolvedArg0 = arg0.resolvingSymlinksInPath()

            for execURL in [arg0, resolvedArg0] {
                let dir = execURL.deletingLastPathComponent()
                candidates.append(dir.appendingPathComponent(Self.launcherBinaryName))
                candidates.append(dir.deletingLastPathComponent().appendingPathComponent("libexec/\(Self.launcherBinaryName)"))
            }

            // XCTest runs inside a test bundle alongside the compiled launcher.
            #if DEBUG
            for bundle in Bundle.allBundles where bundle.bundleURL.pathExtension == "xctest" {
                candidates.append(bundle.bundleURL.deletingLastPathComponent().appendingPathComponent(Self.launcherBinaryName))
            }
            #endif
        }

        var searched: [String] = []
        for url in candidates {
            let path = url.standardizedFileURL.path
            if !searched.contains(path) {
                searched.append(path)
            }
            if fm.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }

        throw ProxyGeneratorError.launcherExecutableNotFound(searchedPaths: searched)
    }

    /// Generates a lightweight, ad-hoc signed `LSUIElement` proxy `.app` bundle with strict overwrite protection
    /// and atomic replacement (`FileManager.replaceItemAt`) so existing proxies survive build/sign failures.
    @discardableResult
    public func generateProxyBundle(
        plan: AppAliasPlan,
        in outputDirectory: URL,
        launcherURL: URL? = nil,
        allowManagedTargetRebind: Bool = false
    ) throws -> URL {
        try ConfigStore.validateSafeOutputDirectory(outputDirectory)

        let fm = FileManager.default
        let resolvedLauncher = try launcherURL ?? locateLauncherExecutable()
        try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let safeDirPath = ConfigStore.canonicalDirectoryPath(outputDirectory)
        let finalBundleURL = outputDirectory.appendingPathComponent("\(plan.proxyBundleName).app", isDirectory: true).standardizedFileURL
        let finalParentPath = ConfigStore.canonicalDirectoryPath(finalBundleURL.deletingLastPathComponent())

        guard finalParentPath == safeDirPath else {
            throw ProxyGeneratorError.pathOutsideOutputDirectory(path: finalBundleURL.path, outputDirectory: safeDirPath)
        }

        // Pre-flight safety check BEFORE creating or modifying anything:
        // Never overwrite symlinks or unmanaged user applications (even with --force).
        func validateDestination() throws {
            guard Self.itemExistsOrIsSymlink(at: finalBundleURL) else { return }
            if Self.isSymbolicLink(at: finalBundleURL) {
                throw ProxyGeneratorError.symlinkConflict(path: finalBundleURL.path)
            }
            let inspection = Self.inspectBundle(at: finalBundleURL)
            guard inspection.isManaged else {
                throw ProxyGeneratorError.unmanagedBundleConflict(path: finalBundleURL.path)
            }
            if !allowManagedTargetRebind,
               let existingTarget = inspection.targetBundleIdentifier,
               existingTarget != plan.app.bundleIdentifier {
                throw ProxyGeneratorError.targetMismatchOnExistingProxy(
                    path: finalBundleURL.path,
                    existingTarget: existingTarget,
                    plannedTarget: plan.app.bundleIdentifier
                )
            }
        }

        try validateDestination()
        let stagingBundleURL = outputDirectory.appendingPathComponent(
            ".\(plan.proxyBundleName).staging-\(UUID().uuidString.prefix(8)).app",
            isDirectory: true
        )

        defer {
            try? fm.removeItem(at: stagingBundleURL)
        }

        let contentsDir = stagingBundleURL.appendingPathComponent("Contents", isDirectory: true)
        let macOSDir = contentsDir.appendingPathComponent("MacOS", isDirectory: true)
        let resourcesDir = contentsDir.appendingPathComponent("Resources", isDirectory: true)

        try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: resourcesDir, withIntermediateDirectories: true)

        // 1. Copy native Mach-O launcher
        let destExec = macOSDir.appendingPathComponent(Self.launcherBinaryName)
        try fm.copyItem(at: resolvedLauncher, to: destExec)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destExec.path)

        // 2. Copy or render target application icon
        let destIcon = resourcesDir.appendingPathComponent("AppIcon.icns")
        let hasIcon = IconExtractor.copyOrRenderIcon(
            from: plan.app.bundleURL,
            iconHint: plan.app.iconFileName,
            to: destIcon
        )

        // 3. Write Info.plist with CFBundleAlternateNames and LSUIElement = true
        var infoPlist: [String: Any] = [
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundlePackageType": "APPL",
            "CFBundleIdentifier": plan.proxyBundleIdentifier,
            "CFBundleName": plan.proxyBundleName,
            "CFBundleDisplayName": plan.proxyBundleName,
            "CFBundleExecutable": Self.launcherBinaryName,
            "CFBundleVersion": plan.app.version ?? "1.0",
            "CFBundleShortVersionString": plan.app.version ?? "1.0",
            "LSMinimumSystemVersion": "13.0",
            "LSUIElement": true,
            "NSHighResolutionCapable": true,
            "CFBundleAlternateNames": plan.alternateNames,
            "SpotPinyinManaged": true,
            "SpotPinyinTargetBundleID": plan.app.bundleIdentifier,
            "SpotPinyinTargetPath": plan.app.bundleURL.path,
            "SpotPinyinChineseName": plan.chineseName,
            "SpotPinyinFingerprint": plan.fingerprint
        ]
        if hasIcon {
            infoPlist["CFBundleIconFile"] = "AppIcon"
        }

        let plistData = try PropertyListSerialization.data(fromPropertyList: infoPlist, format: .xml, options: 0)
        try plistData.write(to: contentsDir.appendingPathComponent("Info.plist"), options: .atomic)

        // 4. Ad-hoc sign staging bundle and verify signature BEFORE touching existing bundle
        let signResult = ProcessRunner.run(codesignExecutable, ["--force", "--sign", "-", stagingBundleURL.path])
        if signResult.exitCode != 0 {
            throw ProxyGeneratorError.codeSignFailed(bundlePath: finalBundleURL.path, output: signResult.output)
        }
        let verifyResult = ProcessRunner.run(codesignExecutable, ["--verify", "--deep", "--strict", stagingBundleURL.path])
        if verifyResult.exitCode != 0 {
            throw ProxyGeneratorError.codeSignFailed(bundlePath: finalBundleURL.path, output: verifyResult.output)
        }

        // 5. True atomic swap into place (existing proxy stays intact if replaceItemAt fails)
        do {
            if Self.itemExistsOrIsSymlink(at: finalBundleURL) {
                try validateDestination()
                _ = try fm.replaceItemAt(
                    finalBundleURL,
                    withItemAt: stagingBundleURL,
                    backupItemName: nil,
                    options: []
                )
            } else {
                try fm.moveItem(at: stagingBundleURL, to: finalBundleURL)
            }
        } catch {
            throw ProxyGeneratorError.atomicSwapFailed(bundlePath: finalBundleURL.path, reason: error.localizedDescription)
        }

        // 6. Register with LaunchServices
        LSRegisterURL(finalBundleURL as CFURL, true)

        return finalBundleURL
    }

    public static func triggerSpotlightImport(directory: URL) {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        _ = ProcessRunner.run("/usr/bin/mdimport", [directory.path])
    }

    public static func unregisterFromLaunchServices(paths: [String]) {
        guard !paths.isEmpty else { return }
        let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        guard FileManager.default.isExecutableFile(atPath: lsregister) else { return }
        _ = ProcessRunner.run(lsregister, ["-u"] + paths)
    }

    public static func isSymbolicLink(at url: URL) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let type = attrs[.type] as? FileAttributeType else {
            return false
        }
        return type == .typeSymbolicLink
    }

    public static func itemExistsOrIsSymlink(at url: URL) -> Bool {
        if FileManager.default.fileExists(atPath: url.path) {
            return true
        }
        return (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    public static func inspectBundle(at url: URL) -> ManagedBundleInspection {
        if isSymbolicLink(at: url) {
            return ManagedBundleInspection(isManaged: false, proxyBundleIdentifier: nil, targetBundleIdentifier: nil, targetPath: nil)
        }
        let contentsURL = url.appendingPathComponent("Contents", isDirectory: true)
        if isSymbolicLink(at: contentsURL) {
            return ManagedBundleInspection(isManaged: false, proxyBundleIdentifier: nil, targetBundleIdentifier: nil, targetPath: nil)
        }
        let infoURL = contentsURL.appendingPathComponent("Info.plist")
        if isSymbolicLink(at: infoURL) {
            return ManagedBundleInspection(isManaged: false, proxyBundleIdentifier: nil, targetBundleIdentifier: nil, targetPath: nil)
        }
        guard let data = try? Data(contentsOf: infoURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return ManagedBundleInspection(isManaged: false, proxyBundleIdentifier: nil, targetBundleIdentifier: nil, targetPath: nil)
        }

        let hasManagedFlag = (plist["SpotPinyinManaged"] as? Bool) == true
        let bid = plist["CFBundleIdentifier"] as? String
        let hasManagedPrefix = bid?.hasPrefix(AppScanner.proxyBundleIDPrefix) == true
        let targetBID = plist["SpotPinyinTargetBundleID"] as? String
        let targetPath = plist["SpotPinyinTargetPath"] as? String

        // Require BOTH SpotPinyinManaged == true AND the dedicated proxy bundle ID prefix
        let isManaged = hasManagedFlag && hasManagedPrefix
            && url.pathExtension.lowercased() == "app"
            && targetBID?.isEmpty == false && targetPath?.hasPrefix("/") == true
            && plist["CFBundleExecutable"] as? String == Self.launcherBinaryName
        return ManagedBundleInspection(
            isManaged: isManaged,
            proxyBundleIdentifier: bid,
            targetBundleIdentifier: targetBID,
            targetPath: targetPath
        )
    }

    static func matchesPlan(at url: URL, plan: AppAliasPlan) -> Bool {
        guard let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return false }
        return info["SpotPinyinFingerprint"] as? String == plan.fingerprint
            && info["SpotPinyinTargetBundleID"] as? String == plan.app.bundleIdentifier
            && info["CFBundleIdentifier"] as? String == plan.proxyBundleIdentifier
            && info["SpotPinyinTargetPath"] as? String == plan.app.bundleURL.path
            && info["CFBundleAlternateNames"] as? [String] == plan.alternateNames
    }

    public static func isSpotPinyinManagedBundle(at url: URL) -> Bool {
        inspectBundle(at: url).isManaged
    }
}

public enum ProcessRunner {
    public struct Result: Sendable {
        public let exitCode: Int32
        public let output: String
    }

    public static func run(_ executable: String, _ arguments: [String]) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
        } catch {
            return Result(exitCode: -1, output: error.localizedDescription)
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        return Result(exitCode: process.terminationStatus, output: text)
    }
}
