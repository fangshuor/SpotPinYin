import Foundation
import CoreServices

public enum ProxyGeneratorError: LocalizedError {
    case launcherExecutableNotFound(searchedPaths: [String])
    case codeSignFailed(bundlePath: String, output: String)

    public var errorDescription: String? {
        switch self {
        case .launcherExecutableNotFound(let paths):
            return "SpotPinyinLauncher executable not found. Searched: \(paths.joined(separator: ", "))"
        case .codeSignFailed(let path, let output):
            return "Failed to ad-hoc codesign proxy bundle at \(path): \(output)"
        }
    }
}

public struct ProxyGenerator: Sendable {
    public static let launcherBinaryName = "SpotPinyinLauncher"
    public let explicitLauncherURL: URL?

    public init(explicitLauncherURL: URL? = nil) {
        self.explicitLauncherURL = explicitLauncherURL
    }

    /// Locates the companion `SpotPinyinLauncher` Mach-O binary next to `spotpinyin`,
    /// inside Homebrew `../libexec`, or in SwiftPM `.build/` directories.
    public func locateLauncherExecutable() throws -> URL {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let explicit = explicitLauncherURL {
            candidates.append(explicit)
        }

        let arg0 = URL(fileURLWithPath: CommandLine.arguments[0])
        let resolvedArg0 = arg0.resolvingSymlinksInPath()

        for execURL in [arg0, resolvedArg0] {
            let dir = execURL.deletingLastPathComponent()
            candidates.append(dir.appendingPathComponent(Self.launcherBinaryName))
            candidates.append(dir.deletingLastPathComponent().appendingPathComponent("libexec/\(Self.launcherBinaryName)"))
        }

        // Fallback for `swift test` where current executable is xctest inside Xcode.app
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        candidates.append(cwd.appendingPathComponent(".build/out/Products/Release/\(Self.launcherBinaryName)"))
        candidates.append(cwd.appendingPathComponent(".build/out/Products/Debug/\(Self.launcherBinaryName)"))
        candidates.append(cwd.appendingPathComponent(".build/apple/Products/Release/\(Self.launcherBinaryName)"))
        candidates.append(cwd.appendingPathComponent(".build/debug/\(Self.launcherBinaryName)"))
        candidates.append(cwd.appendingPathComponent(".build/release/\(Self.launcherBinaryName)"))
        candidates.append(cwd.appendingPathComponent(".build/arm64-apple-macosx/debug/\(Self.launcherBinaryName)"))
        candidates.append(cwd.appendingPathComponent(".build/arm64-apple-macosx/release/\(Self.launcherBinaryName)"))
        candidates.append(cwd.appendingPathComponent(".build/x86_64-apple-macosx/debug/\(Self.launcherBinaryName)"))
        candidates.append(cwd.appendingPathComponent(".build/x86_64-apple-macosx/release/\(Self.launcherBinaryName)"))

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

    /// Generates a lightweight, ad-hoc signed `LSUIElement` proxy `.app` bundle.
    @discardableResult
    public func generateProxyBundle(
        plan: AppAliasPlan,
        in outputDirectory: URL,
        launcherURL: URL? = nil
    ) throws -> URL {
        let fm = FileManager.default
        let resolvedLauncher = try launcherURL ?? locateLauncherExecutable()
        try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let finalBundleURL = outputDirectory.appendingPathComponent("\(plan.proxyBundleName).app", isDirectory: true)
        let stagingBundleURL = outputDirectory.appendingPathComponent(".\(plan.proxyBundleName).tmp-\(UUID().uuidString.prefix(8)).app", isDirectory: true)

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

        // 4. Ad-hoc sign bundle so Gatekeeper and LaunchServices accept it cleanly
        let signResult = ProcessRunner.run("/usr/bin/codesign", ["--force", "--sign", "-", stagingBundleURL.path])
        if signResult.exitCode != 0 {
            throw ProxyGeneratorError.codeSignFailed(bundlePath: finalBundleURL.path, output: signResult.output)
        }

        // 5. Atomically swap into place
        if fm.fileExists(atPath: finalBundleURL.path) {
            try fm.removeItem(at: finalBundleURL)
        }
        try fm.moveItem(at: stagingBundleURL, to: finalBundleURL)

        // 6. Register with LaunchServices
        LSRegisterURL(finalBundleURL as CFURL, true)

        return finalBundleURL
    }

    public static func triggerSpotlightImport(directory: URL) {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        _ = ProcessRunner.run("/usr/bin/mdimport", [directory.path])
    }

    public static func isSpotPinyinManagedBundle(at url: URL) -> Bool {
        let infoURL = url.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return false
        }
        if let managed = plist["SpotPinyinManaged"] as? Bool, managed {
            return true
        }
        if let bid = plist["CFBundleIdentifier"] as? String,
           bid.hasPrefix(AppScanner.proxyBundleIDPrefix) {
            return true
        }
        return false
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
            process.waitUntilExit()
        } catch {
            return Result(exitCode: -1, output: error.localizedDescription)
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        return Result(exitCode: process.terminationStatus, output: text)
    }
}
