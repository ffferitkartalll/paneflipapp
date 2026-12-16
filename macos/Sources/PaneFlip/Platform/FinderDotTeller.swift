import AppKit
import notify
import PaneFlipCore

/// Tells the Dock payload whether Finder has a window open: Finder's process always runs, so its icon's dot would otherwise always show.
final class FinderDotTeller {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Tags = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<UInt64>, Int32) -> CGError
    private typealias OrderedIn = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<DarwinBoolean>) -> CGError

    private var connection: Int32 = 0
    private var tags: Tags?
    private var orderedIn: OrderedIn?
    private var token: Int32 = 0
    /// Finder's open windows at the last look: one of them closing is heard by its number, also when it is already destroyed.
    private var open: Set<CGWindowID> = []
    private var looking = false

    init(watcher: WindowReopenWatching) {
        notify_register_check("dev.paneflip.dockPayload.finderDot", &token)
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let main = dlsym(library, "SLSMainConnectionID"), let tags = dlsym(library, "SLSGetWindowTags"),
              let orderedIn = dlsym(library, "SLSWindowIsOrderedIn") else { return }
        connection = unsafeBitCast(main, to: Connection.self)()
        self.tags = unsafeBitCast(tags, to: Tags.self)
        self.orderedIn = unsafeBitCast(orderedIn, to: OrderedIn.self)
        watcher.onOrder = { [weak self] in self?.heard($0) }
        look()
    }

    deinit { notify_cancel(token) }

    private var finder: pid_t? { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier }

    private func heard(_ window: CGWindowID) {
        guard !looking else { return }
        if !open.contains(window) {
            var id = UnsafeRawPointer(bitPattern: UInt(window))
            let list = CFArrayCreate(nil, &id, 1, nil).flatMap { CGWindowListCreateDescriptionFromArray($0) as? [[String: Any]] }
            guard let owner = list?.first?[kCGWindowOwnerPID as String] as? pid_t, owner == finder else { return }
        }
        // A moment later: closing and minimizing are a few events, and the tags follow them.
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
                  let bounds = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return nil }
            var marks: [UInt64] = [0, 0]
            var isIn: DarwinBoolean = false
            guard tags?(connection, id, &marks, 64) == .success, orderedIn?(connection, id, &isIn) == .success,
                  ClosedWindowState.isOpen(orderedIn: isIn.boolValue, tags: marks[0], height: bounds.height) else { return nil }
            return id
        })
        notify_set_state(token, open.isEmpty ? 1 : 0)
        notify_post("dev.paneflip.dockPayload.finderDot")
    }
}
