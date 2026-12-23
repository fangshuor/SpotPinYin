import AppKit
import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

public enum RuntimeEnvironment {
    /// True when running inside the macOS App Sandbox (Mac App Store distribution).
    public static var isAppSandboxed: Bool {
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    }
}

public protocol CoreSpotlightIndexing: Sendable {
    func indexItems(_ items: [CSSearchableItem]) throws
    func deleteItems(identifiers: [String]) throws
    func deleteDomain(_ domainIdentifier: String) throws
}

public struct SystemCoreSpotlightIndexer: CoreSpotlightIndexing {
    public init() {}

    public func indexItems(_ items: [CSSearchableItem]) throws {
        try CoreSpotlightSyncService.indexItemsSynchronously(items)
    }

    public func deleteItems(identifiers: [String]) throws {
        try CoreSpotlightSyncService.deleteItemsSynchronously(identifiers: identifiers)
    }

    public func deleteDomain(_ domainIdentifier: String) throws {
        let sem = DispatchSemaphore(value: 0)
        var capturedError: Error?
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domainIdentifier]) { error in
            capturedError = error
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 10.0)
        if let err = capturedError { throw err }
    }
}

/// Mac App Store–compliant Spotlight indexing backend powered by `CoreSpotlight` (`CSSearchableIndex`).
/// Used automatically when running inside macOS App Sandbox where writing executable `.app` bundles
/// outside the container is disallowed by App Store Review Guidelines 2.4.5 and 2.5.2.
public enum CoreSpotlightSyncService {
    public static let domainIdentifier = "io.github.fangshuor.spotpinyin.shortcuts"
    private static let bookmarksDefaultsKey = "SpotPinyinSecurityScopedDirectoryBookmarks"

    private struct EncodedTargetPayload: Codable {
        let bid: String
        let path: String
    }

    public static func encodeUniqueIdentifier(bundleIdentifier: String, targetPath: String) -> String {
        let payload = EncodedTargetPayload(bid: bundleIdentifier, path: targetPath)
        guard let data = try? JSONEncoder().encode(payload) else {
            return "spotpinyin:\(bundleIdentifier)"
        }
        return "spotpinyin-v1:" + data.base64EncodedString()
    }

    public static func decodeUniqueIdentifier(_ identifier: String) -> (bundleIdentifier: String, targetPath: String?)? {
        if identifier.hasPrefix("spotpinyin-v1:") {
            let b64 = String(identifier.dropFirst("spotpinyin-v1:".count))
            if let data = Data(base64Encoded: b64),
               let payload = try? JSONDecoder().decode(EncodedTargetPayload.self, from: data) {
                return (payload.bid, payload.path)
            }
        }
        if identifier.hasPrefix("spotpinyin:") {
            return (String(identifier.dropFirst("spotpinyin:".count)), nil)
        }
        return nil
    }

    /// Resolves the target application URL from a `CSSearchableItemActivityIdentifier`.
    public static func resolveTargetApplicationURL(fromUniqueIdentifier identifier: String) -> URL? {
        guard let decoded = decodeUniqueIdentifier(identifier) else { return nil }
        let fm = FileManager.default
        if let path = decoded.targetPath, !path.isEmpty, fm.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path)
            let infoURL = url.appendingPathComponent("Contents/Info.plist")
            if let data = try? Data(contentsOf: infoURL),
               let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
               let actualBID = plist["CFBundleIdentifier"] as? String,
               actualBID.caseInsensitiveCompare(decoded.bundleIdentifier) == .orderedSame {
                return url
            }
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: decoded.bundleIdentifier)
    }

    public static func buildSearchableItem(for plan: AppAliasPlan) -> CSSearchableItem {
        let attr = CSSearchableItemAttributeSet(contentType: .application)
        attr.title = plan.chineseName
        attr.displayName = plan.chineseName
        attr.alternateNames = plan.alternateNames
        let allKeywords = PinyinEngine.deduplicatePreservingOrder(
            [plan.chineseName, plan.proxyBundleName, plan.fullPinyin, plan.initials] + plan.alternateNames
        )
        attr.keywords = allKeywords
        let previewTerms = plan.suggestedTerms.prefix(4).joined(separator: " · ")
        attr.contentDescription = previewTerms.isEmpty
            ? plan.app.spotlightDisplayName
            : "\(plan.app.spotlightDisplayName)  (\(previewTerms))"
        attr.thumbnailData = renderThumbnailPNG(forAppAt: plan.app.bundleURL)

        let uid = encodeUniqueIdentifier(
            bundleIdentifier: plan.app.bundleIdentifier,
            targetPath: plan.app.bundleURL.path
        )
        let item = CSSearchableItem(uniqueIdentifier: uid, domainIdentifier: domainIdentifier, attributeSet: attr)
        item.expirationDate = .distantFuture
        return item
    }

    public static func indexItemsSynchronously(_ items: [CSSearchableItem], index: CSSearchableIndex = .default()) throws {
        guard !items.isEmpty else { return }
        let sem = DispatchSemaphore(value: 0)
        var capturedError: Error?
        index.indexSearchableItems(items) { error in
            capturedError = error
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 10.0)
        if let err = capturedError {
            throw err
        }
    }

    public static func deleteItemsSynchronously(identifiers: [String], index: CSSearchableIndex = .default()) throws {
        guard !identifiers.isEmpty else { return }
        let sem = DispatchSemaphore(value: 0)
        var capturedError: Error?
        index.deleteSearchableItems(withIdentifiers: identifiers) { error in
            capturedError = error
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 10.0)
        if let err = capturedError {
            throw err
        }
    }

    public static func deleteAllDomainItemsSynchronously(index: CSSearchableIndex = .default()) throws {
        let sem = DispatchSemaphore(value: 0)
        var capturedError: Error?
        index.deleteSearchableItems(withDomainIdentifiers: [domainIdentifier]) { error in
            capturedError = error
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 10.0)
        if let err = capturedError {
            throw err
        }
    }

    // MARK: - Security-Scoped Bookmarks for User-Selected Scan Folders in App Sandbox

    public static func saveSecurityScopedDirectory(_ url: URL) throws -> String {
        let bookmark = try url.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        var stored = UserDefaults.standard.dictionary(forKey: bookmarksDefaultsKey) as? [String: Data] ?? [:]
        let standardized = url.standardizedFileURL.path
        stored[standardized] = bookmark
        UserDefaults.standard.set(stored, forKey: bookmarksDefaultsKey)
        return standardized
    }

    public static func startAccessingSavedSecurityScopedDirectories() -> [URL] {
        guard let stored = UserDefaults.standard.dictionary(forKey: bookmarksDefaultsKey) as? [String: Data] else {
            return []
        }
        var active: [URL] = []
        for (_, data) in stored {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ), url.startAccessingSecurityScopedResource() {
                active.append(url)
            }
        }
        return active
    }

    private static func renderThumbnailPNG(forAppAt appURL: URL) -> Data? {
        let icon = NSWorkspace.shared.icon(forFile: appURL.path)
        let px = 128
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: px,
            pixelsHigh: px,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
    }
}
