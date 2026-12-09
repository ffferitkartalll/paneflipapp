import Foundation
import OSLog

/// The app's end of its watcher: a second process of the app's own executable (`RestoreWatcher`), in a session of its own so that nothing that ends
/// the app ends it too, reading from a pipe. The app writes where its windows go; the pipe closing is how the watcher hears that the app is gone,
/// however it went (a quit, a force quit, a crash, a stop from Xcode).
final class RestoreWatcherLink: RestoreWatching {
    static let argument = "--restore-watcher"
    private var pipe: Int32 = -1
    private var sent: [WindowHome]?

    init() {
        var ends: [Int32] = [0, 0]
        guard let executable = Bundle.main.executablePath, Darwin.pipe(&ends) == 0 else { return }
        defer { close(ends[0]) }
        _ = fcntl(ends[1], F_SETFD, FD_CLOEXEC)
        _ = fcntl(ends[1], F_SETNOSIGPIPE, 1)   // a watcher that is gone must not take the app with it
        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_adddup2(&actions, ends[0], 0)
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        let arguments = [executable, Self.argument].map { strdup($0) }
        defer { arguments.forEach { free($0) } }
        var child: pid_t = 0
        guard posix_spawn(&child, executable, &actions, &attributes, arguments + [nil], environ) == 0 else {
            Logger(subsystem: "PaneFlip", category: "restore").error("could not start the watcher")
            close(ends[1])
            return
        }
        pipe = ends[1]
    }

    /// Tells the watcher the windows held now, when they changed: the whole list, ended by the line `end`.
    func send(_ homes: [WindowHome]) {
        guard pipe >= 0, homes != sent else { return }
        sent = homes
        let bytes = Array((homes.map { $0.line + "\n" }.joined() + "end\n").utf8)
        _ = bytes.withUnsafeBytes { write(pipe, $0.baseAddress, $0.count) }
    }
}
