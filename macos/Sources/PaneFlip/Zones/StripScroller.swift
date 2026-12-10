import CoreGraphics
import Foundation
import PaneFlipCore

/// Scrolls the layout of the screen under the pointer, from the shortcut or the pointer resting at the screen's edge. The windows in front in the zones glide themselves
/// (`ScrollStaging`), the windows behind them wait at the display's edge as they always do; then they glide on to the nearest rest position and are put where they belong.
final class StripScroller {
    /// How long the pictures glide on to the rest position.
    private static let glide: TimeInterval = 0.3
    /// Fingers that lifted before the scroll had begun, having gone this far, want one step.
    private static let stepDistance: CGFloat = 80
    /// A frame or two for the windows to be drawn where they now stand, before the pictures go.
    private static let drawTime: TimeInterval = 0.05
    /// A layout this close to a rest is at it, for fingers that catch it on its way.
    private static let arrived: CGFloat = 80

    /// Calls `tick` on every refresh of the display `screen` until it returns false.
    typealias Metronome = (_ screen: ScreenInfo, _ tick: @escaping () -> Bool) -> Void

    private let screens: ScreenProviding
    private let planner: ZonePlanner
    private let viewport: StripViewport
    private let settings: AppSettings
    private let coordinator: StackCoordinator
    private let mover: WindowMover
    private let stage: ScrollStaging
    private let metronome: Metronome
    private let now: () -> TimeInterval
    private weak var refresher: ZoneRefreshing?
    private let reduceMotion: () -> Bool
    private let isBusy: () -> Bool
    private var scrolling: Scrolling?
    /// No scroll is under way, its landing included.
    var isAtRest: Bool { scrolling == nil }
    /// Called when a scroll is over and the windows are in their places.
    var onRest: (() -> Void)?
    /// A glide of the layout begins or is given a new aim: the screen, how far it goes (from, to: layout offsets; from is nil when it goes on from where it is).
    /// The fingers move the layout of a screen: its layout offset. Called as often as the pictures move.
    var onFollow: ((ScreenInfo, _ offset: CGFloat) -> Void)?
    var onGlide: ((ScreenInfo, _ from: CGFloat?, _ to: CGFloat) -> Void)?
    /// A glide by the clock begins or is given a new aim for a zone that was asked for: how far the layout has to go from where it shows now, and the time it takes.
    /// The frame round that zone rides in with its picture.
    var onRide: ((_ shift: CGFloat, _ duration: TimeInterval) -> Void)?
    /// The zone a focus change asked the scroll to bring into view; each scroll that comes to rest goes on until it shows.
    private var revealing: UUID?
    /// Presses that came while a scroll landed, to be done when it is over.
    private var queued: [(edge: ScreenEdge, screen: ScreenInfo)] = []
    private static let mostQueued = 3
    private var ticking = false
    private var ledTicking = false
    private var ledAt: TimeInterval = 0
    private var count = 0

    /// `isBusy`: something else holds the windows (Stage Manager, Mission Control): no scrolling then.
    init(screens: ScreenProviding, planner: ZonePlanner, viewport: StripViewport,
         settings: AppSettings, coordinator: StackCoordinator, mover: WindowMover,
         stage: ScrollStaging, metronome: @escaping Metronome, refresher: ZoneRefreshing,
         reduceMotion: @escaping () -> Bool, isBusy: @escaping () -> Bool,
         now: @escaping () -> TimeInterval = { CFAbsoluteTimeGetCurrent() }) {
        self.screens = screens
        self.planner = planner
        self.viewport = viewport
        self.settings = settings
        self.coordinator = coordinator
        self.mover = mover
        self.stage = stage
        self.metronome = metronome
        self.refresher = refresher
        self.reduceMotion = reduceMotion
        self.isBusy = isBusy
        self.now = now
    }

    // MARK: Scrolling

    /// The shortcut: scrolls the screen under the pointer.
    @discardableResult
    func scroll(toward edge: ScreenEdge) -> Bool {
        let all = screens.screens()
        guard let screen = all.first(where: { $0.cocoaFrame.contains(screens.pointerCocoa) }) ?? all.first else { return false }
        return scroll(toward: edge, on: screen)
    }

    /// Brings the next rest position beyond `edge` of `screen` into view: the pictures glide, the windows land. A scroll that
    /// runs goes on to the next one the same way, or turns back when asked the other way. False when there is nothing more that
    /// way, or the windows are not free to be moved.
    @discardableResult
    func scroll(toward edge: ScreenEdge, on screen: ScreenInfo) -> Bool {
        revealing = nil   // the user's own scroll wins over one a focus change asked for
        return scroll(toward: edge, on: screen, to: nil)
    }

    /// The scroll itself; `wanted` is the rest position to go to (the next one toward `edge` when there is none). `led`: the fingers lead
    /// it, from where the layout is now.
    private func scroll(toward edge: ScreenEdge, on screen: ScreenInfo, to wanted: CGFloat?, led: Bool = false) -> Bool {
        guard settings.values.placementEnabled, !isBusy() else { return false }
        if let current = scrolling {
            if current.phase == .landing, current.screen.key == screen.key, takeOverLanding(led: false) {
                let carried = carryOn(toward: edge, on: screen)
                startGliding()   // to the new aim; with none, back to the rest it came to
                return carried
            }
            if carryOn(toward: edge, on: screen) { return true }
            // A scroll that lands cannot be given a new aim: the press waits for the landing and goes on from there (a few at most, so
            // that a key held down does not go on after it is let go). Without a rest beyond, there is nothing to wait for.
            guard current.phase == .landing, current.screen.key == screen.key, queued.count < Self.mostQueued,
                  nextRest(from: current.target, toward: edge, in: current.geometry) != nil else { return false }
            queued.append((edge, screen))
            return true
        }
        let all = screens.screens()
        guard let (geometry, side) = planner.strip(of: screen, among: all), !side.isEmpty else { return false }
        let offset = geometry.clamped(viewport.offset(for: screen.key))
        guard let target = led ? offset : wanted ?? nextRest(from: offset, toward: edge, in: geometry) else { return false }
        count += 1
        var current = Scrolling(id: count, screen: screen, geometry: geometry, side: side, start: offset,
                                held: held(of: geometry, at: offset), target: target, shown: offset)
        current.led = led
        current.origin = offset
        // The fingers cannot take the layout past its first and its last rest: nothing of the ends gives way, and going back is followed at once.
        if led { current.gesture.limit(to: offset - geometry.range.upperBound ... offset - geometry.range.lowerBound) }
        let fronts = current.held.filter { $0.isFront || $0.slidesTo != nil }
        guard !reduceMotion() else {
            guard !led else { return false }   // nothing to show the fingers' work with: the caller steps instead
            scrolling = current
            land(current, at: target)
            return true
        }
        // No window in any zone of the screen: nothing to photograph or to park. The frame of the island still glides
        // (or follow the fingers), and the layout goes there when they are done.
        guard !fronts.isEmpty else {
            beginGliding(current)
            return true
        }
        current.phase = .covering
        scrolling = current
        let id = current.id
        stage.begin(windows: fronts.map { ScrollWindow(ref: $0.ref, rect: $0.rect, from: $0.slidesFrom, to: $0.slidesTo) }, on: screen, side: side) { [weak self] in self?.covered(id) }
        return true
    }

    /// The focus went to a window in a zone beyond the screen's edge: scrolls straight to the nearest rest position that shows
    /// it, however many areas lie between. The focus went to a zone of the screen itself while the layout is scrolled away from it: scrolls back, so that
    /// no zone beyond the edge is in view. A scroll that runs when this is asked is followed by this one. False when no screen has
    /// the zone out of sight, or the windows are not free to be moved.
    @discardableResult
    func reveal(zone id: UUID, standsAt: ((CGRect) -> Void)? = nil) -> Bool {
        if let current = scrolling {
            // Presses of the shortcut that follow quickly go straight on: the scroll that runs is given a new aim, the rest that shows the zone, instead of the
            // press waiting for the landing and starting a scroll of its own after it.
            var aim = rest(showing: id, from: current.target, on: current.screen, geometry: current.geometry)
            // A scroll that lands is taken over, as a press of the scroll shortcut does: the zone is not in view where it comes to rest.
            if current.phase == .landing, aim != nil, !takeOverLanding(led: false) { aim = nil }
            if let aim {
                aimAt(aim.rest)
                startGliding()
            }
            // The zone stands in view at the rest the scroll heads for (the one it was given, or the one it already has): it tells where, at once. A scroll that
            // lands has nothing to wait for: a zone in view is brought forward at once.
            let target = aim?.rest ?? current.target
            if !current.led, aim != nil || current.phase != .landing && current.geometry.zones(offset: target).first(where: { $0.id == id })?.isOnScreen == true,
               let rect = planner.rect(of: id, at: target, on: current.screen, among: screens.screens()) {
                standsAt?(rect)
                if scrolling?.phase == .gliding { onRide?(target - current.shown, Self.glide) }   // one that is still covering tells when it begins to glide
                return true
            }
            revealing = id
            return false
        }
        let all = screens.screens()
        for screen in all {
            guard let (geometry, side) = planner.strip(of: screen, among: all), !side.isEmpty else { continue }
            let offset = geometry.clamped(viewport.offset(for: screen.key))
            guard geometry.zones(offset: offset).contains(where: { $0.id == id }) else { continue }
            guard let aim = rest(showing: id, from: offset, on: screen, geometry: geometry) else { return false }
            let started = scroll(toward: aim.edge, on: screen, to: aim.rest)
            // Where the zone will stand when the scroll is over, told as the scroll starts.
            if started, let rect = planner.rect(of: id, at: aim.rest, on: screen, among: all) { standsAt?(rect) }
            return started
        }
        return false
    }

    /// The nearest rest position beyond `offset` that shows the zone (all of it, else any of it), and the edge it lies toward; nil when the zone is in view at
    /// `offset` or no rest shows it.
    private func rest(showing id: UUID, from offset: CGFloat, on screen: ScreenInfo, geometry: StripGeometry) -> (edge: ScreenEdge, rest: CGFloat)? {
        let frame = screen.axVisible
        func whole(_ rect: CGRect) -> Bool { rect.minX >= frame.minX - 0.5 && rect.maxX <= frame.maxX + 0.5 }
        let now = geometry.zones(offset: offset).first { $0.id == id }
        // With rests at the lines between zones a view may show part of a screen: a zone that is all in view needs no scroll (not back to its screen either), and one
        // that is cut by an edge is brought in whole.
        let cut = geometry.stopsAtZones && now?.isOnScreen == true && !whole(now!.rect)
        if geometry.stopsAtZones, let now, now.isOnScreen, !cut { return nil }
        if !cut, let home = homeRest(of: id, from: offset, geometry: geometry) { return (offset > home ? .left : .right, home) }
        guard let placed = now, !placed.isOnScreen || cut else { return nil }
        let edge: ScreenEdge = cut ? (placed.rect.maxX > frame.maxX + 0.5 ? .right : .left) : placed.rect.minX >= frame.midX ? .right : .left
        let beyond = edge == .right ? geometry.rests.filter { $0 > offset + 0.5 } : geometry.rests.filter { $0 < offset - 0.5 }.reversed()
        // The nearest rest that shows the whole zone, else the nearest that shows any of it.
        let shown = beyond.compactMap { rest in geometry.zones(offset: rest).first { $0.id == id }.map { (rest, $0) } }.filter { $0.1.isOnScreen }
        let all = shown.first { whole($0.1.rect) }
        return (all ?? (cut ? nil : shown.first)).map { (edge, $0.0) }
    }

    /// The rest position of the screen itself (no zone beyond its edges in view), when `id` is a zone of the screen and the layout is scrolled away from it.
    private func homeRest(of id: UUID, from offset: CGFloat, geometry: StripGeometry) -> CGFloat? {
        guard abs(offset) > 0.5, geometry.zones(offset: 0).first(where: { $0.id == id })?.isOnScreen == true else { return nil }
        return 0
    }

    /// The scroll that runs heads for another rest position.
    private func aimAt(_ target: CGFloat) {
        guard var current = scrolling else { return }
        current.target = target
        if current.phase == .gliding {
            current.glideFrom = current.shown
            current.glideTo = target
            current.glideBegan = now()
            onGlide?(current.screen, nil, target)
        }
        scrolling = current
    }

    /// A scroll has come to rest: the zone a focus change asked for is brought on, if it is not in view yet.
    private func rested() {
        if let id = revealing {
            revealing = nil
            reveal(zone: id)
        }
        // The presses that came while it landed: the first starts a scroll, the rest give it a new aim, one rest further each.
        if scrolling == nil, !queued.isEmpty {
            let pending = queued
            queued = []
            for next in pending { _ = scroll(toward: next.edge, on: next.screen, to: nil) }
        }
        onRest?()
    }

    /// The rest position after `offset` toward `edge`, if there is one.
    private func nextRest(from offset: CGFloat, toward edge: ScreenEdge, in geometry: StripGeometry) -> CGFloat? {
        edge == .right ? geometry.rests.first(where: { $0 > offset + 0.5 }) : geometry.rests.last(where: { $0 < offset - 0.5 })
    }

    /// A scroll that runs gets a new aim: the pictures of every window are on the stage already.
    private func carryOn(toward edge: ScreenEdge, on screen: ScreenInfo) -> Bool {
        guard let current = scrolling, current.screen.key == screen.key, current.phase != .landing,
              let target = nextRest(from: current.target, toward: edge, in: current.geometry) else { return false }
        aimAt(target)
        return true
    }

    // MARK: Pictures

    /// Every window of the screen's zones, with its zone.
    private func held(of geometry: StripGeometry, at offset: CGFloat) -> [Held] {
        geometry.zones(offset: offset).flatMap { placed -> [Held] in
            guard let stack = coordinator.stacks[placed.id] else { return [] }
            // The one that leaves waits left of the new front one: that one waited at the right, and the other way round.
            let leaving = coordinator.leaving.flatMap { stack.refs[$0] != nil && $0 != stack.activeID ? $0 : nil }
            let (to, from) = leaving.map { stack.liesLeftOfFront($0) ? (stack.waitingLeft, stack.waitingRight) : (stack.waitingRight, stack.waitingLeft) } ?? (nil, nil)
            return stack.refs.values.map {
                Held(ref: $0, zone: placed.id, rect: stack.rect, isFront: $0.id == stack.activeID, isParked: stack.isParked,
                     liesLeft: stack.liesLeftOfFront($0.id), slidesFrom: to != nil && $0.id == stack.activeID ? from : nil,
                     slidesTo: $0.id == leaving ? to : nil)
            }
        }
    }

    /// The windows in front are on the stage: the layout glides on to the target.
    private func covered(_ id: Int) {
        guard let current = scrolling, current.id == id, current.phase == .covering else { return }
        beginGliding(current)
    }

    /// The layout glides from where it stands to the target, or follows the fingers that lead it. The pictures, when there are any, are on the stage.
    private func beginGliding(_ started: Scrolling) {
        var current = started
        coordinator.isScrolling = true
        refresher?.refreshPresenters()   // the launchers give way while the windows are held: nothing else of a refresh is needed, and laying out asks the window server about every screen while it moves the windows
        current.phase = .gliding
        current.shown = current.start
        current.glideFrom = current.start
        current.glideTo = current.target
        current.glideBegan = now()
        scrolling = current
        if !current.led {
            onGlide?(current.screen, current.start, current.target)
            onRide?(current.target - current.start, Self.glide)
        }
        if current.led {
            // The pictures follow the fingers, from where they are now; no clock moves them until the fingers lift.
            followFingers()
            return
        }
        startGliding()
    }

    private func startGliding() {
        guard !ticking else { return }
        ticking = true
        guard let screen = scrolling?.screen else { return ticking = false }
        metronome(screen) { [weak self] in self?.frame() ?? false }
    }

    // MARK: Led by the fingers

    /// Whether fingers moving by `delta` (to the right is positive: the zones beyond the left edge come in) have a rest position to go to on the screen under the pointer.
    /// A scroll that runs is taken over whichever way they go.
    func canLead(toward delta: CGFloat) -> Bool {
        if scrolling != nil { return true }
        let all = screens.screens()
        guard let screen = all.first(where: { $0.cocoaFrame.contains(screens.pointerCocoa) }) ?? all.first,
              let (geometry, side) = planner.strip(of: screen, among: all), !side.isEmpty else { return false }
        return nextRest(from: geometry.clamped(viewport.offset(for: screen.key)), toward: delta > 0 ? .left : .right, in: geometry) != nil
    }

    /// Two fingers came down: the layout of the screen under the pointer follows them, with everything beyond its edges, until they
    /// lift. False when this cannot be done (a scroll runs, nothing to scroll, motion is reduced): the caller steps on lifting. A screen with no
    /// window is followed too: the frame of the island and the map of the strip show the fingers' work.
    @discardableResult
    func beginLed() -> Bool {
        revealing = nil
        // Fingers that come down while a scroll is on its way take it over where it is: one that fingers let go of, and also one a
        // key, the wheel over the island or an earlier swipe started. Not while it lands: the windows are being put in their places then.
        if var current = scrolling, current.phase != .landing, !(current.led && !current.released) {
            if !current.led {
                current.led = true
                current.gesture = ScrubGesture()
                current.gesture.limit(to: current.start - current.geometry.range.upperBound ... current.start - current.geometry.range.lowerBound)
            }
            current.released = false
            current.heading = current.glideTo
            current.caughtAt = current.shown
            current.gesture.resume(at: current.start - current.shown)
            scrolling = current
            onFollow?(current.screen, current.shown)   // the pictures stop here: so does the frame of the island
            return true
        }
        if scrolling?.phase == .landing { return takeOverLanding(led: true) }
        guard scrolling == nil else { return false }
        let all = screens.screens()
        guard let screen = all.first(where: { $0.cocoaFrame.contains(screens.pointerCocoa) }) ?? all.first,
              let (geometry, side) = planner.strip(of: screen, among: all), !side.isEmpty,
              geometry.range.lowerBound < geometry.range.upperBound else { return false }
        return scroll(toward: .right, on: screen, to: nil, led: true)
    }

    /// A scroll that lands (its windows are being put in their places) is taken over by fingers or a press: the new scroll goes on from where the old one came to rest.
    /// False when it cannot be done (the old one did not move windows).
    private func takeOverLanding(led: Bool) -> Bool {
        guard let current = scrolling, current.phase == .landing, current.staged else { return false }
        let rest = current.glideTo
        stage.keep()
        count += 1
        var next = Scrolling(id: count, screen: current.screen, geometry: current.geometry, side: current.side, start: rest,
                             held: current.held, target: rest, shown: rest)
        next.origin = current.origin
        next.staged = true
        next.phase = .gliding
        next.glideFrom = rest
        next.glideTo = rest
        next.glideBegan = now()
        if led {
            next.led = true
            next.gesture.limit(to: rest - current.geometry.range.upperBound ... rest - current.geometry.range.lowerBound)
        }
        coordinator.isScrolling = true
        refresher?.refreshPresenters()   // the launchers give way while the windows are held: nothing else of a refresh is needed, and laying out asks the window server about every screen while it moves the windows
        scrolling = next
        if led { followFingers() }
        return true
    }

    /// The fingers moved by `delta` points (to the right is positive: the content follows them, the zones beyond the left edge come in).
    func moveLed(by delta: CGFloat, at time: TimeInterval) {
        // Fingers move before the photographs are on the stage: what they did is not counted, the scroll begins from where they are then.
        guard var current = scrolling, current.led, !current.released else { return }
        guard current.phase == .gliding else {
            current.early += delta
            scrolling = current
            return
        }
        current.gesture.add(delta, at: time)
        scrolling = current
        followFingers()
    }

    /// The fingers lifted: the pictures glide on to the rest position the swipe chose.
    func endLed() {
        guard var current = scrolling, current.led, !current.released else { return }
        current.released = true
        guard current.phase == .gliding else {
            // Lifted before the photographs came: the fingers went somewhere, so the scroll takes the one step they asked for, once they are there.
            current.led = false
            if abs(current.early) >= Self.stepDistance,
               let rest = nextRest(from: current.start, toward: current.early < 0 ? .right : .left, in: current.geometry) { current.target = rest }
            scrolling = current
            return
        }
        scrolling = current
        glideOn()
    }

    /// Where the layout stands for the fingers' work so far: the start less what the content was taken (the gesture keeps that inside the range).
    private func ledPosition(_ current: Scrolling) -> CGFloat { current.start - current.gesture.offset }

    /// Drawn once per refresh of the screen, on its way to the fingers (`FingerCatchUp`).
    private func followFingers() {
        guard let current = scrolling, current.led, current.phase == .gliding else { return }
        if current.released { glideOn(); return }
        guard !ledTicking else { return }
        ledTicking = true
        ledAt = now()
        metronome(current.screen) { [weak self] in self?.ledTick() ?? false }
    }

    private func ledTick() -> Bool {
        guard var current = scrolling, current.led, current.phase == .gliding, !current.released else {
            ledTicking = false
            return false
        }
        let time = now()
        let aim = ledPosition(current)
        current.shown = FingerCatchUp.next(from: current.shown, to: aim, elapsed: time - ledAt)
        ledAt = time
        let settled = current.shown == aim
        scrolling = current
        stage.follow(shift: current.shift)
        onFollow?(current.screen, current.shown)
        if settled { ledTicking = false }
        return !settled
    }

    /// The pictures glide from where the fingers left them to the nearest rest position to where they would come to rest.
    private func glideOn() {
        guard var current = scrolling, current.led, current.phase == .gliding else { return }
        let target = Self.rest(after: current.gesture, among: current.geometry.rests, start: current.start, shown: current.shown,
                               heading: current.heading, caughtAt: current.caughtAt)
        current.target = target
        current.glideFrom = current.shown
        current.glideTo = target
        current.glideBegan = now()
        scrolling = current
        onGlide?(current.screen, current.shown, target)
        startGliding()
    }

    /// The rest a swipe that was let go chooses (the layout's Mission Control scrolls by it too).
    static func rest(after gesture: ScrubGesture, among rests: [CGFloat], start: CGFloat, shown: CGFloat, heading: CGFloat?, caughtAt: CGFloat) -> CGFloat {
        let wanted = start - gesture.landing
        var target = rests.min { abs($0 - wanted) < abs($1 - wanted) } ?? start
        // A flick, however small, goes on to the next rest the way it went: one that falls just short of half the way would come back. The next one
        // from where the fingers took hold: where the layout rested, or, when they caught a glide, where that was (a glide that has all but arrived has arrived).
        if gesture.isFlick {
            let from = heading == nil ? start : caughtAt
            let beyond = rests.filter { wanted > from ? $0 > from + arrived : $0 < from - arrived }
            if let next = beyond.min(by: { abs($0 - wanted) < abs($1 - wanted) }) { target = next }
        }
        // Fingers that caught a glide, rested or went on the way it was going: it goes on to the rest it was heading to, not back to the one it came from.
        if !gesture.isFlick, let heading {
            let moved = shown - caughtAt
            if abs(moved) < ScrubGesture.flickDistance || moved * (heading - caughtAt) > 0 { target = heading }
        }
        return target
    }

    // MARK: Moving

    /// One frame of the display: the pictures glide on to the target.
    private func frame() -> Bool {
        // A glide the fingers have taken over again waits for them.
        guard var current = scrolling, current.phase == .gliding, !(current.led && !current.released) else {
            ticking = false
            return false
        }
        let progress = reduceMotion() ? 1 : min((now() - current.glideBegan) / Self.glide, 1)
        current.shown = progress >= 1 ? current.glideTo : current.glidePosition(at: now(), over: Self.glide)
        scrolling = current
        // The stage may draw each refresh by itself, off the main thread: the glide as it stands now, whatever keeps this thread busy.
        let glide = current
        stage.glide { glide.origin - glide.glidePosition(at: $0, over: Self.glide) }
        guard progress >= 1 else { return true }
        ticking = false
        land(current, at: current.glideTo)
        return false
    }

    // MARK: Landing

    /// The windows go to their zones for the new position (written off the main thread, all together), the zones are worked
    /// out, and the pictures give way to the windows.
    private func land(_ current: Scrolling, at offset: CGFloat) {
        guard let now = scrolling, now.id == current.id else { return }
        scrolling?.phase = .landing
        scrolling?.staged = current.phase == .gliding
        viewport.set(offset, for: current.screen.key)
        let plan = planner.plan(on: screens.screens())
        coordinator.showFocusFrame(in: plan)   // the zone shows at once, while the pictures still cover the screen
        let placed = current.phase == .gliding && stage.land()   // the stage put the windows in front where it drew them
        for held in current.held where !(placed && (held.isFront || held.slidesTo != nil)) {
            if let zone = plan[held.zone] { mover.move(held.ref, to: (held.isFront ? zone.frame : zone.waiting(left: held.liesLeft) ?? zone.frame).origin) }
        }
        mover.flush { [weak self] in self?.landed(current) }
    }

    /// The windows have been written.
    private func landed(_ current: Scrolling) {
        guard scrolling?.id == current.id else { return }   // taken over meanwhile
        // The windows are looked at once more and set right where they are not: one that an app moved or resized meanwhile (or
        // that did not answer) is put back exactly, with its size. The pictures hide this.
        coordinator.isScrolling = false
        refresher?.refreshZones()
        coordinator.finishFocusBeyondTheEdge()   // the windows stand in their places: the pictures hide the window that comes forward
        guard current.phase == .gliding else {
            scrolling = nil
            rested()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.drawTime) { [weak self] in
            guard self?.scrolling?.id == current.id else { return }   // taken over meanwhile
            self?.stage.finish {
                self?.scrolling = nil
                self?.rested()
                // Apps that settle late (a window that fits itself to its new place) are looked at once more.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.refresher?.refreshZones() }
            }
        }
    }
}
