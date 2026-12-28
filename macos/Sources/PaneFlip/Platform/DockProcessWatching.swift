/// Watches the Dock's process: a new Dock has none of the payload the old one had (or WindowManager's: a new one has none of the loader's changes).
protocol DockProcessWatching {
    /// Calls `restarted` on the watcher's queue each time a new Dock is running. The Dock that is running when the watch begins is not reported;
    /// one that starts later, after the Dock quit or while there was none, is.
    func watch(_ restarted: @escaping () -> Void)
    func stop()
    /// Whether there is one now (none for a moment while it restarts).
    var isRunning: Bool { get }
    /// Quits the Dock; the system starts a new one, which is then reported to `watch`.
    func restartDock()
}
