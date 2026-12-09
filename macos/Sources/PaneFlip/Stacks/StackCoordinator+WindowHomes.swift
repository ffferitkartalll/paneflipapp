import CoreGraphics
import Foundation

extension StackCoordinator {
    /// Where the held windows go when the app is gone (`RestoreWatcher`), in `frames` by zone. None while windows are only placed (Stage Manager):
    /// they are not held then, and a quit leaves them where they are.
    func windowHomes(frames: [UUID: CGRect]) -> [WindowHome] {
        guard !placementOnly() else { return [] }
        return stacks.values.sorted { $0.id.uuidString < $1.id.uuidString }.flatMap { stack in
            stack.tabs.compactMap { stack.refs[$0.id] }.map { WindowHome(pid: $0.pid, window: $0.id, frame: frames[stack.id] ?? stack.rect) }
        }
    }
}
