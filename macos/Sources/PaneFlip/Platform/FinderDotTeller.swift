import AppKit
import notify
import PaneFlipCore

/// Tells the Dock payload whether Finder has a window open: Finder's process always runs, so its icon's dot would otherwise always show.
/// A window counts while the window server lists it (on a screen or desktop, minimized or hidden); Finder destroys a window it closes. Only the list's owner, layer and size are read.
final class FinderDotTeller {
    private var token: Int32 = 0
    /// Finder's open windows at the last look: one of them closing is heard by its number, also when it is already destroyed.
    private var open: Set<CGWindowID> = []
    private var looking = false

    init(watcher: WindowReopenWatching) {
        notify_register_check("dev.paneflip.dockPayload.finderDot", &token)
        watcher.onOrder = { [weak self] in self?.heard($0) }
        look()
    }

    deinit { notify_cancel(token) }

    private var finder: pid_t? { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier }

    private func heard(_ window: CGWindowID) {
        guard !looking else { return }
        if !open.contains(window), SkyLightReopenWatcher.owner(of: window)?.pid != finder { return }
        // A moment later: closing and minimizing are a few events, and the list follows them.
        looking = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.looking = false
            self?.look()
        }
    }

    private func look() {
        let pid = finder
        let list = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
        open = Set(list.compactMap { window in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid, window[kCGWindowLayer as String] as? Int == 0,
                  let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  ClosedWindowState.isWindow(height: bounds.height) else { return nil }
            return id
        })
        notify_set_state(token, open.isEmpty ? 1 : 0)
        notify_post("dev.paneflip.dockPayload.finderDot")
    }
}
