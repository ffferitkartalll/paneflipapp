/// The Dock as the service sees it: a test restarts it.
final class FakeDockProcess: DockProcessWatching {
    var isRunning = true
    private(set) var isWatching = false
    private(set) var dockRestarts = 0
    private var restarted: (() -> Void)?

    func watch(_ restarted: @escaping () -> Void) {
        isWatching = true
        self.restarted = restarted
    }

    func stop() {
        isWatching = false
        restarted = nil
    }

    func restartDock() { dockRestarts += 1 }

    func restart() {
        restarted?()
    }
}
