import CoreGraphics
import Foundation
import PaneFlipCore

/// Does what the swipe or the scroll asks for: the layout of the screen follows the fingers toward the zones beyond its edges, a turn of
/// the mouse wheel with the chosen keys held steps, and a swipe up or down opens and closes a Mission Control.
final class ScrollSwitchHandler {
    /// Without pictures to show it with, a swipe over the screen does one step if the fingers have gone this far.
    private static let stepDistance: CGFloat = 80

    private let scroller: StripScroller
    private let grid: ZoneWindowsLeading
    private let layoutGrid: LayoutGridLeading
    /// Whether fingers on the trackpad may move this now (the setting is on, nothing else is being placed). The wheel is asked before it is heard.
    private let allows: (ScrollSwitchTarget) -> Bool
    private var target: ScrollSwitchTarget?
    /// The swipe scrolls the layout's open Mission Control.
    private var scrubbing = false
    /// The layout follows the fingers; when they cannot, `plain` keeps what the fingers did, for the step.
    private var follows = false
    private var plain = ScrubGesture()
    /// A swipe begins when the fingers have shown which way they go, and only if there is a screen that way: toward none it does nothing, the
    /// pictures are not even taken, until the fingers turn back (what they did toward none counts for nothing). What the fingers did meanwhile waits here.
    private var waiting: [(delta: CGFloat, time: TimeInterval)] = []
    private var started = false
    private static let decisionDistance: CGFloat = 2

    init(scroller: StripScroller, grid: ZoneWindowsLeading, layoutGrid: LayoutGridLeading,
         allows: @escaping (ScrollSwitchTarget) -> Bool = { _ in true }) {
        self.allows = allows
        self.layoutGrid = layoutGrid
        self.scroller = scroller
        self.grid = grid
    }

    func handle(_ event: ScrollSwitchEvent) {
        switch event {
        case .began(.strip) where layoutGrid.beginScrub():
            target = nil
            scrubbing = true
        case .moved(let delta, let time) where scrubbing: layoutGrid.scrub(by: delta, at: time)
        case .ended where scrubbing:
            scrubbing = false
            layoutGrid.endScrub()
        case .moved(let delta, let time) where target == .grid: grid.moveLead(by: delta, at: time)
        case .ended where target == .grid:
            grid.endLead()
            target = nil
        case .began(.grid):
            if allows(.grid) { target = .grid }
        case .moved where target == .zoneMissionControl: break   // the system's gesture follows the fingers
        case .ended where target == .zoneMissionControl: target = nil
        case .began(.zoneMissionControl):
            guard allows(.grid) else { return }
            target = grid.armLead() ? .zoneMissionControl : .grid
        case .moved(let delta, let time) where target == .layoutGrid: layoutGrid.moveLead(by: delta, at: time)
        case .ended where target == .layoutGrid:
            layoutGrid.endLead()
            target = nil
        case .began(.layoutGrid):
            if allows(.layoutGrid), !layoutGrid.armLead() { target = .layoutGrid }
        case .began(let aimed):
            guard allows(aimed) else { return }   // its moves and its end find no target and do nothing
            target = aimed
            plain = ScrubGesture()
            waiting = []
            started = false
            follows = false
        case .moved(let delta, let time):
            guard let target else { return }
            guard started else {
                // What the fingers do toward nothing counts for nothing: the swipe begins from where they turn back, not from the way they went.
                guard delta != 0, canGo(target, toward: delta) else { waiting = []; return }
                waiting.append((delta, time))
                guard abs(waiting.reduce(0) { $0 + $1.delta }) >= Self.decisionDistance else { return }
                begin(target)
                started = true
                for early in waiting { move(early.delta, early.time, target) }
                waiting = []
                return
            }
            move(delta, time, target)
        case .ended:
            defer { target = nil; follows = false; started = false; waiting = [] }
            guard started else { return }
            if follows { scroller.endLed() } else if abs(plain.offset) >= Self.stepDistance {
                scroller.scroll(toward: plain.offset < 0 ? .right : .left)
            }
        case .step(.strip, let step) where layoutGrid.turn(step): break
        case .step(let aimed, let step):
            guard allows(aimed) else { return }   // the zone's Mission Control lets the keys through for its closing only
            if aimed == .strip { scroller.scroll(toward: step > 0 ? .right : .left) }
        }
    }

    /// Whether there is something for fingers going `way` to bring in.
    private func canGo(_ target: ScrollSwitchTarget, toward way: CGFloat) -> Bool { target == .strip && scroller.canLead(toward: way) }

    private func begin(_ target: ScrollSwitchTarget) {
        if target == .strip { follows = scroller.beginLed() }
    }

    private func move(_ delta: CGFloat, _ time: TimeInterval, _ target: ScrollSwitchTarget) {
        guard target == .strip else { return }
        if follows { scroller.moveLed(by: delta, at: time) } else { plain.add(delta, at: time) }
    }
}
