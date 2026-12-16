import AppKit

/// Watches the Dock that is running (or another process of the system, by its bundle identifier: WindowManager), and finds the next one by asking
/// again every half second while there is none.
final class RunningDockProcess: DockProcessWatching {
    private let bundleIdentifier: String
    private let queue = DispatchQueue(label: "PaneFlip.dockProcess")
    private var source: DispatchSourceProcess?
    private var timer: DispatchSourceTimer?
    private var restarted: (() -> Void)?
    private var stopped = false

    init(bundleIdentifier: String = "com.apple.dock") {
        self.bundleIdentifier = bundleIdentifier
    }

    deinit {
        source?.cancel()
        timer?.cancel()
    }

    func watch(_ restarted: @escaping () -> Void) {
        queue.async { [weak self] in
            guard let self, !self.stopped else { return }
            self.restarted = restarted
            self.look()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopped = true
            self.source?.cancel()
            self.source = nil
            self.timer?.cancel()
            self.timer = nil
            self.restarted = nil
        }
    }

    /// A Dock that only ends is started again by launchd after a wait that grows with every quick end, up to minutes with no Dock at all, so its job is loaded
    /// anew, which starts it at once. The Dock is killed first: one that ends by itself writes its tiles as they stand, the added ones too, to its preferences.
    func restartDock() {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.forceTerminate()
        // The payload reads this left behind as a crash while it made its bars, and makes none for two minutes: an end asked for here is no crash.
        try? FileManager.default.removeItem(at: DockPayloadService.defaultOwnerFile.deletingLastPathComponent().appendingPathComponent("second-bar-starting"))
        let domain = "gui/\(getuid())"
        guard launchctl(["bootout", "\(domain)/com.apple.Dock.agent"]) else { return }
        // The job may take a moment to be gone, and a Mac left without it has no Dock: asked until it is taken.
        for _ in 0..<50 {
            if launchctl(["bootstrap", domain, "/System/Library/LaunchAgents/com.apple.Dock.plist"]) { break }
            usleep(200_000)
        }
        _ = launchctl(["kickstart", "\(domain)/com.apple.Dock.agent"])
    }

    private func launchctl(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// Watches the Dock that is running now; when there is none, asks again shortly until one is.
    private func look() {
        guard !stopped, source == nil, timer == nil else { return }
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first, !dock.isTerminated else {
            waitForDock()
            return
        }
        let source = DispatchSource.makeProcessSource(identifier: dock.processIdentifier, eventMask: .exit, queue: queue)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.source?.cancel()
            self.source = nil
            self.waitForDock()
        }
        self.source = source
        source.resume()
    }

    private func waitForDock() {
        guard !stopped, timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.5, repeating: 0.5)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first, !dock.isTerminated else { return }
            self.timer?.cancel()
            self.timer = nil
            self.restarted?()
            self.look()
        }
        self.timer = timer
        timer.resume()
    }
}
