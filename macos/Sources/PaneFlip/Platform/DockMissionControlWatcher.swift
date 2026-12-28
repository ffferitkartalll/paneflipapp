import AppKit
import notify

/// Hears the Dock say so on macOS 26, where it draws Mission Control itself: the window server tells no other app of the Dock's window there. The Dock says it only
/// to who asked that very Dock, so each new one, whose payload tells that it is there, is asked again.
final class DockMissionControlWatcher: MissionControlWatching {
    var onChange: ((Bool) -> Void)?
    private(set) var isOpen = false
    private var token = NOTIFY_TOKEN_INVALID
    private var observer: AXObserver?
    /// Asking the Dock waits for its answer: not on the main thread.
    private let queue = DispatchQueue(label: "PaneFlip.missionControlWatch", qos: .userInteractive)

    private static let exit = "AXExposeExit", names = ["AXExposeShowAllWindows", "AXExposeShowFrontWindows", exit]

    init() {
        notify_register_dispatch("dev.paneflip.dockPayload.exposeStarted", &token, .main) { [weak self] _ in self?.listen() }
        listen()
    }

    deinit { notify_cancel(token) }

    private func listen() {
        heard(open: false)   // an earlier Dock may have ended with it open
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        let callback: AXObserverCallback = { _, _, name, refcon in
            guard let refcon else { return }
            Unmanaged<DockMissionControlWatcher>.fromOpaque(refcon).takeUnretainedValue().heard(open: name as String != DockMissionControlWatcher.exit)
        }
        var made: AXObserver?
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier,
              AXObserverCreate(dock, callback, &made) == .success, let made else { return }
        observer = made
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
        let refcon = Unmanaged.passUnretained(self).toOpaque()   // lives as long as the app (`AppContainer`)
        queue.async {
            for name in Self.names { AXObserverAddNotification(made, AXUIElementCreateApplication(dock), name as CFString, refcon) }
        }
    }

    private func heard(open: Bool) {
        guard open != isOpen else { return }
        isOpen = open
        onChange?(open)
    }
}
