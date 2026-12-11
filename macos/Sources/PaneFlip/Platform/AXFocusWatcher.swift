import AppKit
import ApplicationServices

/// An accessibility observer on the app in front, made anew when another one comes to the front.
final class AXFocusWatcher: FocusWatching {
    private var onChange: (() -> Void)?
    private var observer: AXObserver?
    /// Asking an app waits for its answer, which a busy one is slow to give: not on the main thread.
    private let queue = DispatchQueue(label: "PaneFlip.focusWatch", qos: .userInteractive)

    func start(onChange: @escaping () -> Void) {
        self.onChange = onChange
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { self?.watch(app.processIdentifier) }
        }
        if let app = NSWorkspace.shared.frontmostApplication { watch(app.processIdentifier) }
    }

    private func watch(_ pid: pid_t) {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            Unmanaged<AXFocusWatcher>.fromOpaque(refcon).takeUnretainedValue().onChange?()
        }
        var made: AXObserver?
        guard pid != ProcessInfo.processInfo.processIdentifier, AXObserverCreate(pid, callback, &made) == .success, let made else { return }
        observer = made
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
        let refcon = Unmanaged.passUnretained(self).toOpaque()   // lives as long as the app (`AppContainer`)
        queue.async {
            let app = AXUIElementCreateApplication(pid)
            // shortcut: an app that does not answer now (still starting) is not asked again; the engine's tick still sees its focus, 0.5 s late.
            for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification] {
                AXObserverAddNotification(made, app, name as CFString, refcon)
            }
        }
    }
}
