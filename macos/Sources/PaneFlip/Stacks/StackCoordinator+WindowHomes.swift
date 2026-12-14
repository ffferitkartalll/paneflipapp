import CoreGraphics
import Foundation

extension StackCoordinator {
    /// Where the held windows go when the app is gone (`RestoreWatcher`), in `frames` by zone. None while windows are only placed (Stage Manager):
    /// they are not held then, and a quit leaves them where they are.
    func windowHomes(frames: [UUID: CGRect]) -> [WindowHome] {
        guard !placementOnly() else { return [] }
        // Those of hidden apps and minimized ones have left their zones but may stand at the edge: they have homes too.
        let stowed = unseen.merging(away) { hidden, _ in hidden }.compactMap { id, window in
            (frames[window.zone] ?? stacks[window.zone]?.rect).map { WindowHome(pid: window.pid, window: id, frame: $0) }
        }
        return stowed + stacks.values.sorted { $0.id.uuidString < $1.id.uuidString }.flatMap { stack in
            stack.tabs.compactMap { stack.refs[$0.id] }.map { WindowHome(pid: $0.pid, window: $0.id, frame: frames[stack.id] ?? stack.rect) }
        }
    }
}
