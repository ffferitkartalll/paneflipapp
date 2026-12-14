import CoreGraphics
import Foundation
import PaneFlipCore

/// Keeps the holder told which apps' new windows wait where, and takes a held window into its zone at once.
final class ArrivalHolds {
    private let holder: ArrivalHolding
    private let reopens: WindowReopenWatching
    private let windows: WindowSystem
    private let memory: StackMemory
    private let coordinator: StackCoordinator
    private let settings: AppSettings
    private let restorer: WindowRestorer
    private let isAllowed: () -> Bool
    private let background: (@escaping () -> Void) -> Void
    private let main: (@escaping () -> Void) -> Void
    private let pause: () -> Void
    private let isHidden: (pid_t) -> Bool
    private let isMinimized: (WindowRef) -> Bool
    private let afterSlide: (@escaping () -> Void) -> Void
    /// Minimized windows that left their zones: the zone each returns to, and where it was last put meanwhile.
    private var minimized: [CGWindowID: (ref: WindowRef, zone: UUID, at: CGRect?)] = [:]
    private let later: (@escaping () -> Void) -> Void
    /// Windows that left their zones because their app was hidden: held until they are back, so they slide in from the waiting place.
    private var hidden: [CGWindowID: (pid: pid_t, zone: UUID)] = [:]

    init(holder: ArrivalHolding, reopens: WindowReopenWatching, windows: WindowSystem, memory: StackMemory, coordinator: StackCoordinator, settings: AppSettings, restorer: WindowRestorer,
         isAllowed: @escaping () -> Bool,
         isHidden: @escaping (pid_t) -> Bool,
         afterSlide: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.23, execute: $0) },
         later: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: $0) },
         background: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.global(qos: .userInteractive).async(execute: $0) },
         main: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) },
         pause: @escaping () -> Void = { Thread.sleep(forTimeInterval: 0.05) }) {
        self.holder = holder
        self.reopens = reopens
        self.windows = windows
        self.memory = memory
        self.coordinator = coordinator
        self.settings = settings
        self.restorer = restorer
        self.isAllowed = isAllowed
        self.isHidden = isHidden
        self.isMinimized = windows.isMinimized
        self.afterSlide = afterSlide
        self.later = later
        self.background = background
        self.main = main
        self.pause = pause
        holder.onRestoring = { [weak self] in self?.restoring($0) }
        holder.onArrival = { [weak self] in self?.arrived($0, of: $1) }
        reopens.onReopen = { [weak holder] in holder?.take($0) }
        coordinator.onArrivalMissed = { [weak self] in self?.letGo($0) }
    }

    /// The places as they are now; a zone out of sight, or with no waiting place at an edge, holds nothing.
    func update() {
        var places: [String: CGPoint] = [:]
        if isAllowed() {
            let ignored = Set(settings.values.ignoredApps)
            let visible = coordinator.visibleZoneIDs
            var seen: Set<String> = []   // an app belongs where its first remembered window is, as in `WindowRestorer`
            for record in memory.records where visible.contains(record.zoneID) && !record.bundleID.isEmpty && !ignored.contains(record.bundleID) {
                guard seen.insert(record.bundleID).inserted, let stack = coordinator.stacks[record.zoneID], !stack.isParked,
                      let place = stack.waitingRight ?? stack.waitingLeft else { continue }
                places[record.bundleID] = place.origin
            }
        }
        holder.hold(places)
        for id in Array(minimized.keys) { follow(id) }
        holder.holdMinimized(minimized.filter { isAllowed() && coordinator.visibleZoneIDs.contains($0.value.zone) && coordinator.stack(containing: $0.key) == nil }.map(\.key))
        holder.holdHidden(hidden.compactMapValues { window in
            guard isAllowed(), coordinator.visibleZoneIDs.contains(window.zone), let stack = coordinator.stacks[window.zone], !stack.isParked else { return nil }
            return (stack.waitingRight ?? stack.waitingLeft)?.origin
        })
    }

    /// A window left its zone; one of a hidden app is held, and slides in when it is back.
    func left(_ window: WindowRef, zone: UUID) {
        guard isAllowed() else { return }
        if !isHidden(window.pid) {
            guard isMinimized(window) else { return }
            minimized[window.id] = (window, zone, nil)
            return later { [self] in update() }   // listed once it is out of its zone
        }
        hidden[window.id] = (window.pid, zone)
        coordinator.arriving.insert(window.id)
        coordinator.stow(window, zone: zone)
        update()
    }

    /// The Dock grows a window out of its tile to where the window stands, so a minimized one is put where its zone is now.
    /// True when it was written.
    @discardableResult
    private func follow(_ id: CGWindowID) -> Bool {
        guard isAllowed(), !coordinator.isScrolling, coordinator.stack(containing: id) == nil, let window = minimized[id],
              let frame = coordinator.stacks[window.zone]?.frame, frame != window.at else { return false }
        guard isMinimized(window.ref), !coordinator.isIgnored(window.ref) else {   // back, closed or left alone: no longer ours to move
            minimized[id] = nil
            coordinator.forgetAway(id)
            return false
        }
        minimized[id]?.at = frame
        coordinator.putAway(window.ref, zone: window.zone, at: frame)
        return true
    }

    /// The Dock holds a minimized window back: it goes to where its zone is, and the one in the zone goes to the edge first.
    private func restoring(_ id: CGWindowID) {
        let zone = minimized[id]?.zone
        let moved = follow(id)
        let slid = isAllowed() && zone.map(coordinator.slideAway) == true
        guard moved || slid else { return holder.restore() }
        // shortcut: a click right after a scroll waits a fixed time for the move, not for its landing; wait for it if a jump shows.
        afterSlide { [self] in holder.restore() }
    }

    func unhidden(_ pid: pid_t) {
        let ids = hidden.filter { $0.value.pid == pid }.map(\.key)
        guard !ids.isEmpty else { return }
        for id in ids { arrived(id, of: pid) }
        // Held on until the slides have taken them: let go any earlier, one would show in its zone first.
        later { [self] in
            for id in ids { hidden[id] = nil }
            for id in ids { coordinator.unseen[id] = nil }
            update()
        }
    }

    private func arrived(_ id: CGWindowID, of pid: pid_t) {
        // One still in its zone has no way to slide in.
        guard isAllowed(), coordinator.stack(containing: id) == nil else { return letGo(id) }
        coordinator.arriving.insert(id)
        background { [self] in
            // The app lists a window it has just made a moment later; one it never lists (a panel) is let go soon.
            for attempt in 0..<6 {
                if attempt > 0 { pause() }
                let list = windows.windows(ofApp: pid)
                guard list.contains(where: { $0.id == id }) else { continue }
                return main { [self] in
                    restorer.restore(onlyApp: pid, listed: [pid: list])
                    if coordinator.stack(containing: id) == nil { giveUp(id) }   // left alone (on another display)
                }
            }
            main { [self] in giveUp(id) }
        }
    }

    private func giveUp(_ id: CGWindowID) {
        coordinator.arriving.remove(id)
        letGo(id)
    }

    /// One of a hidden app is not let go here: not yet moved to the edge (one behind the app's front window), it would show in its zone. `unhidden` drops it.
    private func letGo(_ id: CGWindowID) {
        if hidden[id] == nil { holder.release(id) }
    }
}
