import CoreGraphics
import Foundation
import PaneFlipCore

/// Slides windows of a zone past each other when another one comes to the front: the one that leaves goes to its waiting place while the one that comes
/// leaves its own. The Dock payload draws them (no app is asked), and the landing puts them where they were drawn.
final class ZoneSlide {
    private static let duration: TimeInterval = 0.22
    private let warps: WindowWarping
    private let frames: ([CGWindowID]) -> [CGWindowID: CGRect]
    private let screen: (CGRect) -> ScreenInfo?
    private let metronome: (ScreenInfo, @escaping () -> Bool) -> Void
    private let isAllowed: () -> Bool
    private let now: () -> TimeInterval
    private let later: (@escaping () -> Void) -> Void
    private var moves: [CGWindowID: Move] = [:]
    private var ticking = false
    /// A scroll took the windows over: it sends its own warps.
    var isTakenOver: () -> Bool = { false }
    /// The windows are held elsewhere (the zone's Mission Control): the slide lets go.
    var isHeld: () -> Bool = { false }
    /// These windows were let go, or did not land where they should: the caller places them.
    var onStranded: (Set<CGWindowID>) -> Void = { _ in }

    init(warps: WindowWarping, frames: @escaping ([CGWindowID]) -> [CGWindowID: CGRect], screen: @escaping (CGRect) -> ScreenInfo?,
         metronome: @escaping (ScreenInfo, @escaping () -> Bool) -> Void, isAllowed: @escaping () -> Bool,
         now: @escaping () -> TimeInterval = { CFAbsoluteTimeGetCurrent() },
         later: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: $0) }) {
        self.warps = warps
        self.frames = frames
        self.screen = screen
        self.metronome = metronome
        self.isAllowed = isAllowed
        self.now = now
        self.later = later
    }

    func isSliding(_ id: CGWindowID) -> Bool { moves[id] != nil }

    /// Slides `incoming` from its waiting place (`left` or `right`) to `front`, and those of `others` that stand there to their targets. Returns the windows it
    /// moves; empty when there is nothing to slide (the caller then places the windows at once).
    /// `arrivingFrom` is where a held new window is drawn (`ArrivalHolds`): it slides from there, at the size it has by now.
    func slide(_ incoming: CGWindowID, to front: CGRect, left: CGRect?, right: CGRect?,
               others: [CGWindowID: CGRect], arrivingFrom: CGPoint? = nil, inTurn: Bool = false) -> Set<CGWindowID> {
        guard isAllowed(), !isTakenOver(), !isHeld(), let screen = screen(front) else { return [] }
        let standing = frames([incoming] + Array(others.keys))
        let time = now()
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1.5 }
        func start(_ id: CGWindowID, to target: CGRect) -> CGPoint? {
            guard let real = standing[id], near(real.width, target.width), near(real.height, target.height) else { return nil }
            return moves[id].map { position($0, at: time) } ?? real.origin
        }
        var front = front
        let from: CGPoint
        if let arrivingFrom {
            guard let real = standing[incoming] else { return [] }
            front.size = real.size   // an app may keep a size of its own
            from = arrivingFrom
        } else {
            guard let standingAt = start(incoming, to: front),
                  moves[incoming] != nil || [left, right].contains(where: { $0.map { $0 != front && near($0.minX, standingAt.x) } ?? false }) else { return [] }
            from = standingAt
        }
        let clip = CGRect(x: screen.cocoaFrame.minX, y: screen.axVisible.minY, width: screen.cocoaFrame.width, height: screen.axVisible.height)
        func add(_ id: CGWindowID, from: CGPoint, to target: CGRect) {
            moves[id] = Move(size: target.size, from: from, to: target.origin, began: time, clip: clip)
        }
        add(incoming, from: from, to: front)
        var slid: Set<CGWindowID> = [incoming]
        for (id, target) in others {
            // Only the one that leaves the zone (or is on its way): the rest already wait.
            guard let from = start(id, to: target), moves[id] != nil || near(from.x, front.minX), !near(from.x, target.minX) else { continue }
            add(id, from: from, to: target)
            slid.insert(id)
        }
        // In turn: the ones leaving go first, the coming one stays where it waits until they have.
        if inTurn, slid.count > 1 { moves[incoming] = Move(size: front.size, from: from, to: front.origin, began: time + Self.duration, clip: clip) }
        send(at: time)   // before the next refresh: nothing is seen jumping
        if !ticking {
            ticking = true
            metronome(screen) { [weak self] in self?.tick() ?? false }
        }
        return slid
    }

    /// Slides the window standing at `front` out to `place`. False when it does not stand there.
    func slideOut(_ id: CGWindowID, from front: CGRect, to place: CGPoint) -> Bool {
        guard isAllowed(), !isTakenOver(), !isHeld(), let screen = screen(front), let real = frames([id])[id], abs(real.minX - front.minX) < 1.5 else { return false }
        let time = now()
        let clip = CGRect(x: screen.cocoaFrame.minX, y: screen.axVisible.minY, width: screen.cocoaFrame.width, height: screen.axVisible.height)
        moves[id] = Move(size: real.size, from: real.origin, to: place, began: time, clip: clip)
        send(at: time)
        if !ticking {
            ticking = true
            metronome(screen) { [weak self] in self?.tick() ?? false }
        }
        return true
    }

    /// The windows are no longer ours to move: their warps go, they stay where they are.
    func drop<S: Sequence>(_ ids: S) where S.Element == CGWindowID {
        var dropped = false
        for id in ids where moves.removeValue(forKey: id) != nil { dropped = true }
        if dropped { send(at: now()) }
    }

    private func tick() -> Bool {
        if isTakenOver() { moves = [:] }
        if !moves.isEmpty, isHeld() {
            let held = Set(moves.keys)
            moves = [:]
            warps.warp([])
            onStranded(held)
        }
        let time = now()
        guard !moves.isEmpty else { ticking = false; return false }
        send(at: time)
        guard moves.values.allSatisfy({ time - $0.began >= Self.duration }) else { return true }
        warps.land()
        let landed = moves
        moves = [:]
        ticking = false
        check(landed)
        return false
    }

    /// A landing that failed (a Dock just restarted) would leave the front window at the edge. Windows that did land are not written: an app that has not heard
    /// of the move yet would take the write wrongly.
    private func check(_ landed: [CGWindowID: Move]) {
        later { [self] in
            let standing = frames(Array(landed.keys))
            let stranded = Set(landed.filter { id, move in
                guard moves[id] == nil, let real = standing[id] else { return false }
                return abs(real.minX - move.to.x) > 1.5 || abs(real.minY - move.to.y) > 1.5
            }.keys)
            if !stranded.isEmpty { onStranded(stranded) }
        }
    }

    private func send(at time: TimeInterval) {
        warps.warp(moves.map { id, move in
            let point = position(move, at: time)
            return WindowWarp(window: id, size: move.size, target: CGRect(origin: CGPoint(x: point.x.rounded(), y: point.y.rounded()), size: move.size),
                              clip: move.clip)
        })
    }

    /// Ease-out: fast at first, landing softly.
    private func position(_ move: Move, at time: TimeInterval) -> CGPoint {
        let t = 1 - pow(1 - min(max((time - move.began) / Self.duration, 0), 1), 3)
        return CGPoint(x: move.from.x + (move.to.x - move.from.x) * t, y: move.from.y + (move.to.y - move.from.y) * t)
    }
}
