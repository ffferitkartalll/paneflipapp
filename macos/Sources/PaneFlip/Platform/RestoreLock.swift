import Foundation

/// Held shared by every running copy of the app from before its first change to the system until it ends, and taken alone by the watcher of an
/// ended copy while it restores: a watcher never undoes what a running app did, and an app started meanwhile waits until the restore is over.
enum RestoreLock {
    private static func open() -> Int32 {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/PaneFlip")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return Darwin.open(folder.appendingPathComponent("restore.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    }

    /// For the app: waits for a restore going on, then holds the lock until the process ends.
    static func holdAsApp() {
        flock(open(), LOCK_SH)
    }

    /// For the watcher: true when no app holds the lock (an ending one lets go within the two seconds); then held until the watcher ends.
    static func takeAsWatcher() -> Bool {
        let file = open()
        for _ in 0..<40 {
            if flock(file, LOCK_EX | LOCK_NB) == 0 { return true }
            usleep(50_000)
        }
        return false
    }
}
