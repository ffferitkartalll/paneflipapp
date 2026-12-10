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

    init(holder: ArrivalHolding, reopens: WindowReopenWatching, windows: WindowSystem, memory: StackMemory, coordinator: StackCoordinator, settings: AppSettings, restorer: WindowRestorer,
         isAllowed: @escaping () -> Bool,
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
        self.background = background
        self.main = main
        self.pause = pause
        holder.onArrival = { [weak self] in self?.arrived($0, of: $1) }
        reopens.onReopen = { [weak holder] in holder?.take($0) }
        coordinator.onArrivalMissed = { [weak holder] in holder?.release($0) }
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
    }

    private func arrived(_ id: CGWindowID, of pid: pid_t) {
        // One still in its zone has no way to slide in.
        guard isAllowed(), coordinator.stack(containing: id) == nil else { return holder.release(id) }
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
        holder.release(id)
    }
}
