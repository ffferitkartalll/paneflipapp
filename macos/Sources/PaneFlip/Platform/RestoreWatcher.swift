import AppKit
import OSLog

/// The watcher's own run (`RestoreWatcherLink` starts it): waits for the app to be gone, then puts macOS back to normal.
struct RestoreWatcher {
    let windows: WindowSystem
    let capsLock: HIDCapsLockControl
    let gesture: MissionControlGestureControlling
    let optionTiling: OptionTilingControlling
    let dock: DockProcessWatching
    private let log = Logger(subsystem: "PaneFlip", category: "restore")
    /// How long after the app's end a new copy is waited for before anything is restored.
    // shortcut: a copy that comes later than this is restored under and restarts the Dock once more; have the new copy signal the watcher if a slow launch shows it.
    private static let handoff: TimeInterval = 2

    func run() {
        let appProcess = getppid()   // the app started this process
        var told = Data()
        while true {   // until the app's end of the pipe closes
            let more = FileHandle.standardInput.availableData
            if more.isEmpty { break }
            told.append(more)
            // Only the last whole list matters.
            let lists = String(decoding: told, as: UTF8.self).components(separatedBy: "end\n")
            if lists.count > 2 { told = Data((lists[lists.count - 2] + "end\n" + lists[lists.count - 1]).utf8) }
        }
        let ended = Date()
        let slid = DarwinDockSlideWaiter()   // from the app's end on: the payload slides the Dock's bars off the screen and says so
        // Read now: a copy started in this one's place writes its own.
        let owner = try? String(contentsOf: DockPayloadService.defaultOwnerFile, encoding: .utf8)
        guard RestoreLock.takeAsWatcher(notBefore: ended + Self.handoff) else {   // another copy of the app runs: what is changed is its own
            log.notice("the app is gone, another copy runs: nothing restored")
            return
        }
        log.notice("the app is gone, restoring (accessibility: \(windows.isTrusted))")
        // WindowManager goes at once: a gesture cut short must not leave it waiting.
        _ = gesture.set(on: false)
        optionTiling.set(blocked: false)
        // The bars slide off the screen before WindowManager goes (its restart blanks the other displays for a moment).
        // (Only when the payload is in this app's Dock: the owner file names this app. Without the payload nothing says the bars slid.)
        if owner?.components(separatedBy: "\n").first == String(appProcess) { slid.wait(timeout: 1.6) }
        if !MissionControlShield.isDocks { restart("WindowManager") }   // nothing of it is changed there
        capsLock.giveBack()
        restartDock()
        place(WindowHome.lastList(in: String(decoding: told, as: UTF8.self)))
    }

    /// WindowManager carries the loader's changes and the Dock the payload; a new one of each has neither. The Dock goes a second after
    /// WindowManager, so that the payload, which sees the app gone within half a second, has taken its warps off. Ends when both run again, so that
    /// an app started meanwhile finds them.
    private func restartDock() {
        sleep(1)
        dock.restartDock()
        log.notice("restarted Dock")
        for _ in 0..<50 {
            usleep(200_000)
            if !pids("com.apple.dock").isEmpty && !pids("com.apple.WindowManager").isEmpty { break }
        }
        sleep(1)
        log.notice("running now: Dock \(pids("com.apple.dock")), WindowManager \(pids("com.apple.WindowManager"))")
        // The payload's list of the windows it kept out of Mission Control: the new WindowManager knows them all.
        try? FileManager.default.removeItem(at: DockPayloadService.defaultOwnerFile.deletingLastPathComponent().appendingPathComponent("zone-kept"))
    }

    private func pids(_ bundleIdentifier: String) -> [pid_t] {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).filter { !$0.isTerminated }.map(\.processIdentifier)
    }

    private func restart(_ name: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = [name]
        guard (try? process.run()) != nil else { return log.error("could not restart \(name, privacy: .public)") }
        process.waitUntilExit()
        log.notice("restarted \(name, privacy: .public): killall \(process.terminationStatus)")
    }

    // shortcut: Accessibility lists the windows of the desktops in view only, so a window parked on another desktop stays at the edge; walk the desktops if that shows.
    private func place(_ homes: [WindowHome]) {
        var placed = 0
        for (pid, wanted) in Dictionary(grouping: homes, by: \.pid) {
            let refs = windows.windows(ofApp: pid)
            for home in wanted {
                if let ref = refs.first(where: { $0.id == home.window }) { windows.setFrame(home.frame, of: ref); placed += 1 }
            }
        }
        log.notice("\(placed) of \(homes.count) windows put in their zones")
    }
}
