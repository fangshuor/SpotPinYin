import Darwin
import Foundation

@_silgen_name("flock")
private func c_flock(_ fd: Int32, _ operation: Int32) -> Int32

public enum FileLockError: LocalizedError, Equatable {
    case lockAcquisitionFailed(path: String, errnoValue: Int32)
    case lockBusy(path: String)

    public var errorDescription: String? {
        switch self {
        case .lockAcquisitionFailed(let path, let err):
            return "Could not open lock file at \(path) (errno \(err))."
        case .lockBusy(let path):
            return "Another SpotPinyin operation is already running for this directory (lock busy: \(path))."
        }
    }
}

/// Advisory POSIX `flock` lock preventing concurrent sync/clean/uninstall mutations from corrupting state.
public final class AdvisoryFileLock {
    public let lockFileURL: URL
    private var fileDescriptor: Int32 = -1

    public init(lockFileURL: URL) {
        self.lockFileURL = lockFileURL
    }

    public func acquire(timeoutSeconds: TimeInterval = 2.0) throws {
        let dir = lockFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let fd = Darwin.open(lockFileURL.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            throw FileLockError.lockAcquisitionFailed(path: lockFileURL.path, errnoValue: errno)
        }

        let deadline = Date().addingTimeInterval(max(0, timeoutSeconds))
        while true {
            if c_flock(fd, LOCK_EX | LOCK_NB) == 0 {
                self.fileDescriptor = fd
                return
            }
            let err = errno
            if err != EWOULDBLOCK && err != EAGAIN {
                Darwin.close(fd)
                throw FileLockError.lockAcquisitionFailed(path: lockFileURL.path, errnoValue: err)
            }
            if Date() >= deadline {
                Darwin.close(fd)
                throw FileLockError.lockBusy(path: lockFileURL.path)
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    public func release() {
        guard fileDescriptor >= 0 else { return }
        _ = c_flock(fileDescriptor, LOCK_UN)
        Darwin.close(fileDescriptor)
        fileDescriptor = -1
    }

    deinit {
        release()
    }

    public static func withLock<T>(
        at lockURL: URL,
        timeoutSeconds: TimeInterval = 2.0,
        dryRun: Bool = false,
        body: () throws -> T
    ) throws -> T {
        if dryRun { return try body() }
        let lock = AdvisoryFileLock(lockFileURL: lockURL)
        try lock.acquire(timeoutSeconds: timeoutSeconds)
        defer { lock.release() }
        return try body()
    }
}
