import Foundation

/// Held shared by every running copy of the app from before its first change to the system until it ends, and taken alone by the watcher of an
/// ended copy while it restores: a watcher never undoes what a running app did, and an app started meanwhile waits until the restore is over.
enum RestoreLock {
    static let defaultFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/PaneFlip/restore.lock")

    private static func open(_ file: URL) -> Int32 {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return Darwin.open(file.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    }

    /// For the app: waits for a restore going on, then holds the lock until the process ends.
    @discardableResult
    static func holdAsApp(at file: URL = defaultFile) -> Int32 {
        let held = open(file)
        flock(held, LOCK_SH)
        return held
    }

    /// For the watcher: true when no app holds the lock (an ending one lets go within the two seconds); then held until the watcher ends.
    /// Not before `notBefore`: a copy started in the ended one's place (Xcode's Run over a running app) takes the lock first, and nothing is restored under it.
    static func takeAsWatcher(at file: URL = defaultFile, notBefore: Date = .distantPast) -> Bool {
        Thread.sleep(forTimeInterval: max(0, notBefore.timeIntervalSinceNow))
        let lock = open(file)
        for _ in 0..<40 {
            if flock(lock, LOCK_EX | LOCK_NB) == 0 { return true }
            usleep(50_000)
        }
        close(lock)
        return false
    }
}
