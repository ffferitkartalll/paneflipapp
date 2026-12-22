import CoreGraphics
import Foundation
import PaneFlipCore

/// The live stacks of every zone and the operations on them: snap, select, release, reorder.
/// It is the only place where the persistent memory (`StackMemory`) and real windows are kept in step.
final class StackCoordinator {
    private(set) var stacks: [UUID: ZoneStack] = [:]
    private(set) var visibleZoneIDs: Set<UUID> = []
    /// The zone of the window that had the focus at the last look (see `followFocus`); nil when that window is in none.
    private(set) var focusedZoneID: UUID?
    /// Windows the user took out of their zone (or a newcomer pushed out): an app's rule must not pull them back.
    /// Kept for the session only.
    private(set) var pulledOut: Set<CGWindowID> = []
    /// When each app was last opened (by the island, a layout, or from the Dock): its window goes to the app's slot wherever it opens, also on another display than the zone's.
    private var openedAt: [String: Date] = [:]
    /// Windows the user sent to another zone from a Dock: they travel there, in front of their new zone, when they are attached.
    private(set) var sentAway: Set<CGWindowID> = []
    func noteSent(windows ids: [CGWindowID]) { sentAway.formUnion(ids) }
    /// An app added to a zone by hand: its windows in no zone come forward there, as moved ones do, those dragged or keyed out of a zone too (the restorer leaves those alone).
    func rejoin(windows ids: [CGWindowID]) {
        pulledOut.subtract(ids)
        noteSent(windows: ids.filter { !memory.boundWindowIDs.contains($0) })
    }
    func noteOpened(app bundleID: String) { openedAt[bundleID] = Date() }
    func justOpened(_ bundleID: String) -> Bool { openedAt[bundleID].map { Date().timeIntervalSince($0) < 15 } ?? false }
    /// The window that had the focus at the last look (see `followFocus`).
    private var lastFocusedID: CGWindowID?
    /// The window that had the focus at the last look, as a handle (see `followFocus`).
    private(set) var lastFocused: WindowRef?

    /// The window in focus as the last look saw it: asking the app that has the focus on the main thread would hold the main thread for as long as the app takes to
    /// answer (a mail client that is busy takes a quarter of a second, the limit). A new look is started at once, off the main thread.
    func focusedWindowCached() -> WindowRef? {
        followFocus()
        return lastFocused
    }
    /// Runs the question "which window has the focus" off the main thread (nil: where it is asked, in tests). The app that has just come to the front
    /// can be slow to answer it (a mail client busy bringing its window up held the whole app for about a second); asked here, the answer would
    /// hold up everything else, the island and the slides included.
    var focusQueue: ((@escaping () -> Void) -> Void)?
    private var askingFocus = false
    private var askAgain = false
    /// The size a window had before a zone took it in, for giving it back when the user pulls it out.
    private var originalSizes: [CGWindowID: CGSize] = [:]
    /// Called when the zone the focus goes to changed by a shortcut or a click, before the window has it: the island lights the zone at once.
    var onFocusMoved: (() -> Void)?
    /// Moves a rectangle from where the system arranges the displays to where they stand on the desk (the moves from one display to the next follow the desk).
    var deskRect: (CGRect) -> CGRect = { $0 }
    /// The display a rectangle belongs to (nil when that is not known): the focus goes on to another display only after the zones of its own, beyond its edge included.
    var displayOf: (CGRect) -> String? = { _ in nil }
    /// Called when a stack changed in a way the island should show (window added, tab switched).
    var onActivity: ((UUID) -> Void)?
    /// A window was added to a zone or taken out of one by the person: the island tells it, with a button to undo it.
    var onWindowChange: ((WindowChange) -> Void)?
    /// The window that was enlarged is back in its zone (or gone): the island closes its message.
    var onEnlargementEnd: (() -> Void)?
    /// The usable area of the screen that shows most of a rectangle (nil: none shows it).
    var usableAreaOf: (CGRect) -> CGRect? = { _ in nil }
    /// The margin the layout of the screen that holds a zone keeps round the screen's edges.
    var edgeMarginOf: (CGRect) -> CGFloat = { _ in 0 }
    var glide: WindowGlide?
    /// Another window coming to the front of a zone slides in from the edge (nil: at once).
    var slide: ZoneSlide? {
        didSet {
            slide?.isTakenOver = { [weak self] in self?.isScrolling ?? true }
            slide?.isHeld = { [weak self] in self.map { $0.exposesZone || $0.zoneHeld() } ?? true }
            slide?.onStranded = { [weak self] ids in
                for stack in self?.stacks.values.filter({ !ids.isDisjoint(with: $0.refs.keys) }) ?? [] { self?.arrange(stack, except: []) }
            }
        }
    }
    /// While set, `apply(plan:)` glides the windows in front to their zones instead of putting them there at once.
    var glidesPlacement = false
    /// Windows of hidden apps, kept at the edge until they are back: no slide draws them from the zone, and nothing moves them into it.
    var unseen: [CGWindowID: (pid: pid_t, zone: UUID)] = [:]
    /// Minimized windows out of their zones that were put where they are to come back (`ArrivalHolds`).
    private(set) var away: [CGWindowID: (pid: pid_t, zone: UUID)] = [:]
    /// New windows held at their zone's waiting place (`ArrivalHolds`): each slides in as its zone takes it.
    var arriving: Set<CGWindowID> = []
    /// A held window that was not slid in: it is let go.
    var onArrivalMissed: (CGWindowID) -> Void = { _ in }
    /// With Stage Manager on, the window server decides which windows are shown, and the app does one thing: a dropped
    /// window is sized and placed by its zone. Nothing is held, remembered, stacked or followed, and nothing that was
    /// remembered before is changed.
    var placementOnly: () -> Bool = { false }
    /// A screen's layout is being scrolled: its windows follow the fingers, nothing else writes their frames or asks them
    /// anything, and the island follows.
    var isScrolling = false
    /// Windows are in motion in a way that makes a look at the window list untrue.
    var blocksClosedWindowCheck: Bool { isScrolling || exposesZone || zoneHeld() }
    /// A zone's Mission Control is open, readied or gone a moment ago (`ZoneMissionControl`): the other windows are kept out of it, not closed, and
    /// any Mission Control is the zone's.
    var exposesZone = false {
        didSet {
            guard exposesZone != oldValue else { return }
            if !exposesZone {
                settleChoice()
                parkFetched()
            }
        }
    }
    /// Whether the Dock holds a zone right now (read live: the Dock keeps a zone at the gesture's start, before the app is told).
    var zoneHeld: () -> Bool = { false }
    /// A zone was given back and no look at the window list has found every window in place since: the system's list lags behind the Dock's give-back, so a window
    /// is only taken for closed when two looks in a row miss it (`ClosedWindowMonitor`).
    var zoneJustGivenBack = false
    /// Highlights the zone the focus went to (a keyboard shortcut moved it): its rectangle.
    var flashZone: (CGRect) -> Void = { _ in }
    /// The frame of a zone the layout is about to scroll into view, at the place it will stand: it may wait and come in with the scroll. Without it, `flashZone`.
    var flashZoneAhead: ((CGRect) -> Void)?
    /// Called when the focus moved to a window: the layout scrolls to its zone if it is out of sight beyond the screen's edge, or back to the screen itself
    /// if the zone is one of the screen's own and the layout is scrolled away.
    var onFocusBeyondTheEdge: ((UUID) -> Void)?
    /// A shortcut or a click on the island moved the focus to a zone: the layout should scroll to it (beyond the edge) or back (a zone of the screen itself),
    /// without showing the map of the strip. It tells where the zone will stand when the scroll is over, as the scroll starts. True when a scroll started
    /// or runs: the window comes forward when it is over.
    var onReachBeyondTheEdge: ((UUID, _ standsAt: @escaping (CGRect) -> Void) -> Bool)?

    private let windows: WindowSystem
    private let memory: StackMemory
    private let settings: AppSettings
    private let apps: AppCatalog

    init(windows: WindowSystem, memory: StackMemory, settings: AppSettings, apps: AppCatalog) {
        self.windows = windows
        self.memory = memory
        self.settings = settings
        self.apps = apps
    }

    // MARK: Zones

    /// Makes `zones` (id → rectangle) the visible set, keeping stacks of zones that remain and re-framing their windows.
    func apply(zones: [UUID: CGRect]) {
        apply(plan: zones.mapValues { PlannedZone(rect: $0) })
    }

    /// The same for a plan that may hold zones scrolled out of sight: their windows wait at the display's edge.
    /// Runs a call that writes to an app's windows on the queue of that app, off the main thread (nil: where it is made, in tests).
    var placeQueue: ((pid_t, @escaping () -> Void) -> Void)?

    /// `place`, off the main thread: reading and writing a window waits for its app, and an app that is slow to answer (a mail client takes a quarter of a second for each
    /// call) must not hold the main thread, which every zone change and every focus move would do.
    private func placeLater(_ ref: WindowRef, at frame: CGRect, then: (() -> Void)? = nil) {
        guard ref.id != enlarged?.window.id else { return }   // an enlarged window is not put in its zone until its time is up
        guard let placeQueue else {
            place(ref, at: frame)
            then?()
            return
        }
        placeQueue(ref.pid) { [weak self] in
            self?.place(ref, at: frame)
            if let then { DispatchQueue.main.async(execute: then) }
        }
    }

    func apply(plan: [UUID: PlannedZone]) {
        visibleZoneIDs = Set(plan.keys)
        for (id, zone) in plan {
            let stack = stacks[id] ?? ZoneStack(id: id)
            stacks[id] = stack
            if stack.frame != zone.frame { slide?.drop(stack.refs.keys) }
            stack.rect = zone.rect
            stack.isParked = zone.isParked
            stack.number = zone.number
            stack.order = zone.order
            stack.frame = zone.frame
            stack.waitingLeft = zone.waitingLeft
            stack.waitingRight = zone.waitingRight
            guard !placementOnly(), !isScrolling else { continue }   // a scroll is moving the windows
            for tab in stack.tabs {
                guard let ref = stack.refs[tab.id], ref.id != enlarged?.window.id, slide?.isSliding(ref.id) != true else { continue }
                glide?.cancel(ref.id)
                if glidesPlacement, let glide, tab.id == stack.activeID, !stack.isParked { glide.glide(ref, to: stack.frame) } else { placeLater(ref, at: frame(of: tab.id, in: stack)) }
            }
        }
    }

    /// Where a window of `stack` stands: the zone's frame for the one in front, the waiting place at the display's edge for the others (the zone shows nothing else).
    /// Where each window of the zone is put (the moves themselves may still be on their way).
    func places(of zone: UUID) -> [CGWindowID: CGRect] {
        guard let stack = stacks[zone] else { return [:] }
        return stack.refs.keys.reduce(into: [:]) { $0[$1] = frame(of: $1, in: stack) }
    }

    private func frame(of id: CGWindowID, in stack: ZoneStack) -> CGRect {
        if unseen[id] != nil, let place = stack.waitingRight ?? stack.waitingLeft { return place }
        guard id != stack.activeID else { return stack.frame }
        return (stack.liesLeftOfFront(id) ? stack.waitingLeft : stack.waitingRight) ?? stack.frame
    }

    /// Every window of the zone goes where it belongs now that another one may be in front.
    /// `moved` are windows something else is already moving; nil lets the arranging slide them.
    private func arrange(_ stack: ZoneStack, except moved: Set<CGWindowID>? = nil) {
        guard !placementOnly(), !isScrolling else { return }
        let moved = moved ?? slideToFront(of: stack)
        for tab in stack.tabs where !moved.contains(tab.id) {
            if let ref = stack.refs[tab.id] { placeLater(ref, at: frame(of: tab.id, in: stack)) }
        }
    }

    /// A window chosen in Mission Control has the focus: it takes its zone at once, so the focus that is read for it later finds it there and slides
    /// nothing. Only that zone changes. The order of the windows tells nothing here: the system's list is out of order while the Dock gives them back.
    private func settleChoice() {
        guard let chosen = windows.focusedWindow()?.id, let stack = visibleStacks.first(where: { $0.refs[chosen] != nil }), chosen != stack.activeID else { return }
        stack.activeID = chosen
        arrange(stack, except: [])
        onActivity?(stack.id)
    }

    /// The zone's front window slides to the edge, to make way for one coming back. False when there is none to slide.
    func slideAway(zone: UUID) -> Bool {
        guard let slide, let stack = stacks[zone], !stack.isParked, let front = stack.activeID, front != enlarged?.window.id,
              let place = stack.waitingRight ?? stack.waitingLeft else { return false }
        return slide.slideOut(front, from: stack.frame, to: place.origin)
    }

    /// A card of Mission Control was chosen: its window, waiting behind the front one at the display's edge, goes to the zone now, so the card lands in the zone. True when
    /// it was moved, and `then` runs once the app has put it there. The zone's front window takes its place at the edge once the choice is settled (`settleChoice`).
    func fetchToZone(_ id: CGWindowID, then: @escaping () -> Void) -> Bool {
        guard exposesZone, let stack = stack(containing: id), !stack.isParked, id != stack.activeID, unseen[id] == nil, away[id] == nil, let ref = stack.refs[id],
              ref.id != enlarged?.window.id else { return false }
        fetched.insert(stack.id)
        placeLater(ref, at: stack.frame, then: then)
        return true
    }

    /// Zones that had a window fetched (`fetchToZone`) while Mission Control was open.
    private var fetched: Set<UUID> = []

    /// Mission Control is over: the windows fetched and not chosen (a card pressed and let go elsewhere) go back to the edge behind their zone's front one.
    private func parkFetched() {
        let zones = fetched
        fetched = []
        for id in zones { stacks[id].map { arrange($0, except: []) } }
    }

    /// A window of a hidden app, about to leave its zone, goes to the zone's waiting place while it is out of sight.
    func stow(_ ref: WindowRef, zone: UUID) {
        unseen[ref.id] = (ref.pid, zone)
        if let stack = stacks[zone], let place = stack.waitingRight ?? stack.waitingLeft { placeLater(ref, at: place) }
    }

    /// A window that left its zone for the Dock is put where it is to come back.
    func putAway(_ ref: WindowRef, zone: UUID, at frame: CGRect) {
        guard !placementOnly() else { return }
        away[ref.id] = (ref.pid, zone)
        placeLater(ref, at: frame)
    }

    /// One that is back or closed is not put anywhere any more.
    func forgetAway(_ id: CGWindowID) { away[id] = nil }

    private func slideToFront(of stack: ZoneStack) -> Set<CGWindowID> {
        guard let slide, !stack.isParked, !blocksClosedWindowCheck, let front = stack.activeID, stack.refs[front] != nil, front != enlarged?.window.id else { return [] }
        let others = stack.refs.keys.filter { $0 != front && $0 != enlarged?.window.id && unseen[$0] == nil }
        return slide.slide(front, to: stack.frame, left: stack.waitingLeft, right: stack.waitingRight,
                           others: Dictionary(uniqueKeysWithValues: others.map { ($0, frame(of: $0, in: stack)) }))
    }

    /// Puts a window at a frame, writing only what differs: a window already there is left alone (an app redraws, and
    /// flashes, when it is written to), one of the right size is only moved.
    private func place(_ ref: WindowRef, at frame: CGRect) {
        guard let now = windows.frame(of: ref) else { return windows.setFrame(frame, of: ref) }
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1.5 }
        let sameSize = near(now.width, frame.width) && near(now.height, frame.height)
        if sameSize && near(now.minX, frame.minX) && near(now.minY, frame.minY) { return }
        if sameSize { windows.setPosition(frame.origin, of: ref) } else { windows.setFrame(frame, of: ref) }
    }

    /// The zones in view (not the ones scrolled away).
    var visibleStacks: [ZoneStack] { visibleZoneIDs.compactMap { stacks[$0] }.filter { !$0.isParked } }

    func zoneID(at point: CGPoint) -> UUID? {
        // The widened rectangles of neighbours overlap, so exact containment must win; the Set order is random.
        let stacks = visibleStacks
        return (stacks.first { $0.rect.contains(point) } ?? stacks.first { $0.rect.insetBy(dx: -4, dy: -4).contains(point) })?.id
    }

    func prune(keeping alive: Set<UUID>) {
        stacks = stacks.filter { alive.contains($0.key) }
    }

    func stack(containing windowID: CGWindowID) -> ZoneStack? {
        stacks.values.first { $0.refs[windowID] != nil }
    }

    /// Every window currently held by a stack.
    var heldWindows: [WindowRef] { stacks.values.flatMap { Array($0.refs.values) } }

    // MARK: Membership

    /// Snaps a window into a zone and remembers it there.
    func snap(_ ref: WindowRef, into zoneID: UUID, raise: Bool = true) {
        guard let zone = stacks[zoneID], !isIgnored(ref) else { return }
        guard !placementOnly() else {
            if let glide { glide.glide(ref, to: zone.rect) } else { windows.setFrame(zone.rect, of: ref) }
            return
        }
        let before = stack(containing: ref.id)?.id
        // A window moved from one zone to another goes back between the slots it stood between.
        let near = before == nil ? nil : memory.index(ofWindow: ref.id).map { memory.neighbours(ofSlot: $0) }
        if before != zoneID {
            record(.init(kind: .added, window: ref, title: title(of: ref), zone: zoneID, zoneBefore: before, frameBefore: before == nil ? windows.frame(of: ref) : nil,
                         slotBefore: near?.before, slotAfter: near?.after))
        }
        unsnap(window: ref.id)
        pulledOut.remove(ref.id)
        let slot = memory.remember(zoneID: zoneID, bundleID: apps.app(pid: ref.pid)?.bundleID ?? "", title: "")
        // A zone beyond the screen's edge keeps its windows out of sight: the window is put there without being brought forward.
        if !raise { zone.activeID = ref.id }   // in front of its zone, though its app is not brought forward
        attach(ref, toSlot: slot, raise: raise && !zone.isParked, glide: true)
        if !raise { arrange(zone, except: [ref.id]) }
    }

    /// Whether the window belongs to an app the user asked PaneFlip to leave alone.
    func isIgnored(_ ref: WindowRef) -> Bool {
        apps.app(pid: ref.pid).map { settings.values.ignoredApps.contains($0.bundleID) } ?? false
    }

    /// An app was added to the ignored apps: its windows leave their zones where they stand. The slots stay, so the apps
    /// return to their zones if they are taken off the list.
    func releaseIgnoredApps() {
        let ignored = Set(settings.values.ignoredApps)
        for stack in stacks.values {
            for tab in stack.tabs where ignored.contains(tab.bundleID) { release(window: tab.id) }
        }
    }

    /// Puts a live window into the zone its memory slot names, at the position the user arranged.
    /// With `glide` the window travels to the zone instead of jumping there (a window the user just dropped).
    func attach(_ ref: WindowRef, toSlot slot: Int, raise: Bool, glide: Bool = false) {
        guard memory.records.indices.contains(slot), let stack = stacks[memory.records[slot].zoneID] else { return }
        let sent = sentAway.remove(ref.id) != nil
        let raise = raise || sent, glide = glide || sent
        if originalSizes[ref.id] == nil, let size = windows.frame(of: ref)?.size { originalSizes[ref.id] = size }
        let appName = apps.app(pid: ref.pid)?.name ?? "?"
        let bundleID = apps.app(pid: ref.pid)?.bundleID ?? ""
        let title = windows.title(of: ref) ?? appName
        memory.bind(slot: slot, toWindow: ref.id, title: title)
        stack.refs[ref.id] = ref
        away[ref.id] = nil   // back in a zone: its home is the zone's
        let position = stack.tabs.filter { (memory.index(ofWindow: $0.id) ?? Int.max) < slot }.count
        stack.tabs.insert(.init(id: ref.id, title: title, appName: appName, bundleID: bundleID, icon: apps.icon(pid: ref.pid)), at: position)
        stack.refreshNames()
        if stack.activeID == nil { stack.activeID = ref.id }
        if arriving.remove(ref.id) != nil {
            stack.activeID = ref.id
            slideIn(ref, to: stack)
            onActivity?(stack.id)
            return
        }
        if glide, raise, !stack.isParked, let mover = self.glide {
            stack.activeID = ref.id
            windows.raise(ref)
            mover.glide(ref, to: stack.rect)
            arrange(stack, except: [ref.id])   // the window glides in; the one it covers goes to the edge
            onActivity?(stack.id)
            return
        }
        placeLater(ref, at: frame(of: ref.id, in: stack))
        if raise { select(ref.id, in: stack) } else { onActivity?(stack.id) }
    }

    /// A held window takes the zone's frame first, still drawn at the waiting place, then slides in while the one it covers slides out.
    private func slideIn(_ ref: WindowRef, to stack: ZoneStack) {
        let frame = stack.frame
        let finish = { [weak self] in
            guard let self else { return }
            let others = stack.refs.keys.filter { $0 != ref.id && $0 != self.enlarged?.window.id && self.unseen[$0] == nil }
            var slid: Set<CGWindowID> = []
            if let slide, !stack.isParked, stack.activeID == ref.id, let place = stack.waitingRight ?? stack.waitingLeft {
                slid = slide.slide(ref.id, to: frame, left: stack.waitingLeft, right: stack.waitingRight,
                                   others: Dictionary(uniqueKeysWithValues: others.map { ($0, self.frame(of: $0, in: stack)) }), arrivingFrom: place.origin, inTurn: unseen[ref.id] != nil)
            }
            if slid.isEmpty { onArrivalMissed(ref.id) }
            arrange(stack, except: slid.union([ref.id]))
        }
        // One kept at the edge is not moved into the zone: unhidden, it would show there. The slide takes it there.
        guard unseen[ref.id] == nil else { return finish() }
        guard let placeQueue else {
            place(ref, at: frame)
            return finish()
        }
        placeQueue(ref.pid) { [weak self] in
            self?.place(ref, at: frame)
            DispatchQueue.main.async(execute: finish)
        }
    }

    /// A click on a card of the island: the window comes to the front of its zone at once. A zone without the focus takes it (one beyond the
    /// screen's edge is scrolled into view first, and the window comes forward there).
    func clickSelect(_ id: CGWindowID, in stack: ZoneStack) {
        guard !placementOnly(), let ref = stack.refs[id] else { return }
        if let old = stack.activeID, old != id { leftFront = (old, Date().addingTimeInterval(2)) }
        guard stack.id != focusedZoneID else { return select(id, in: stack) }
        stack.activeID = id
        onActivity?(stack.id)
        if focusPending?.zone == stack.id { focusPending?.ref = ref }
        focus(zone: stack.id)
        if !stack.isParked, focusPending?.zone != stack.id { select(id, in: stack) }
    }

    /// The window a click took the front from, until the focus has been seen to leave it (2 s at most).
    private var leftFront: (id: CGWindowID, until: Date)?

    /// A focus that still reads the window we left is not believed: it has not caught up with the move yet.
    private func focusIsStale(_ id: CGWindowID, in stack: ZoneStack) -> Bool {
        guard let left = leftFront else { return false }
        if id != left.id || id == stack.activeID || left.until < Date() { leftFront = nil; return false }
        return true
    }

    /// A click on a zone of the island: the focus goes to the front window of that zone, unless the focus is in the zone already (or it
    /// has no window). A zone beyond the screen's edge is scrolled into view first. At once, with no frame sliding over from the zone that had the focus, as it does for the shortcuts.
    func focus(zone id: UUID) {
        guard !placementOnly(), focusedZoneID != id,
              let target = stacks[id], let active = target.activeID, let ref = target.refs[active] else { return }
        // The highlight goes at once, and the app is asked off the main thread: an app that is slow to answer (a mail client busy bringing its window up)
        // must neither keep the highlight waiting nor hold the whole app. What is read back from it is not believed until it has caught up (2 s at most).
        chosenFocus = (id, ref.id, Date().addingTimeInterval(4))
        focusedZoneID = id
        onFocusMoved?()
        // Beyond the screen's edge, or on the screen with the layout scrolled away: as for the shortcuts, the layout scrolls and the window comes forward once
        // it stands there (flashed: a click on the island shows no frame, as for a zone that is in view).
        if onReachBeyondTheEdge?(id, { _ in }) == true || target.isParked {
            focusPending = (id, ref, Date().addingTimeInterval(4), true)
            return
        }
        chosenFocus?.until = Date().addingTimeInterval(2)
        if let focusQueue { focusQueue { [windows] in windows.raise(ref) } } else { windows.raise(ref) }
    }

    /// The window and zone a click on the island chose, until the focus has been seen there.
    private var chosenFocus: (zone: UUID, window: CGWindowID, until: Date)?

    /// Control+Option+O/K/L/;: the focus goes to the front window of the zone beside the zone of the window in focus (the zone of the window
    /// under the pointer when that one is in none). Past the last zone on the screen to the left or to the right it goes on to the zones
    /// beyond the screen's edge, which the layout scrolls into view, and after those to the zones of another display. Nothing happens where there is no such zone.
    ///
    /// A press only moves the place the focus is going to (`chosenFocus`) and asks the layout to bring that zone into view; the window comes forward
    /// once the zone is in view and nothing scrolls. Presses that follow quickly, with scrolls and landings in between, start from the place the
    /// last one went to and end on the last one: they do not depend on the app having caught up, nor on where the scroll is.
    func focusZone(toward direction: ZoneDirection) {
        guard settings.values.zoneNavigationEnabled, !placementOnly() else { return }
        let from = chosenFocus.flatMap { $0.until > Date() ? stacks[$0.zone] : nil } ?? focusedZoneID.flatMap { stacks[$0] }
            ?? focusedWindowCached().flatMap { stack(containing: $0.id) }
        if let from { return moveFocus(from: from, toward: direction) }
        // The window in focus is in no zone: the zone of the window under the pointer is the start. The app is asked off the main thread.
        guard let focusQueue else {
            guard let hit = windows.windowUnderPointer(), let stack = stack(containing: hit.ref.id) else { return }
            return moveFocus(from: stack, toward: direction)
        }
        focusQueue { [self] in
            let hit = windows.windowUnderPointer()
            DispatchQueue.main.async { [self] in
                if let hit, let stack = stack(containing: hit.ref.id) { moveFocus(from: stack, toward: direction) }
            }
        }
    }

    private func moveFocus(from current: ZoneStack, toward direction: ZoneDirection) {
        func candidate(_ stack: ZoneStack) -> (id: UUID, rect: CGRect, number: Int, display: String?) { (stack.id, deskRect(stack.rect), stack.order, displayOf(stack.rect)) }
        let visible = visibleStacks.filter { $0.id != current.id && !$0.isEmpty }.map(candidate)
        let currentRect = deskRect(current.rect)
        let display = displayOf(current.rect)
        func nearest(_ zones: [(id: UUID, rect: CGRect, number: Int, display: String?)]) -> UUID? {
            ZoneNeighbour.nearest(to: currentRect, number: current.order, among: zones.map { (id: $0.id, rect: $0.rect, number: $0.number) }, toward: direction)
        }
        let own = { (zone: (id: UUID, rect: CGRect, number: Int, display: String?)) in zone.display == display }
        let horizontal = direction == .left || direction == .right
        let beyond = horizontal ? stacks.values.filter { $0.isParked && !$0.isEmpty && $0.id != current.id }.map(candidate) : []
        // From a zone out of sight the nearest of all of its display, not the first one on the screen: the zones between are not skipped. Else on the screen
        // first; none that way: the nearest zone with windows beyond the edge, the one next to the screen first; none there either: the zones of another display.
        let next = current.isParked ? nearest((visible + beyond).filter(own)) ?? nearest(visible.filter { !own($0) })
            : nearest(visible.filter(own)) ?? nearest(beyond.filter(own)) ?? nearest(visible.filter { !own($0) })
        guard let id = next, let target = stacks[id], let active = target.activeID, let ref = target.refs[active] else { return }
        chosenFocus = (id, ref.id, Date().addingTimeInterval(4))
        focusedZoneID = id
        onFocusMoved?()
        focusPending = (id, ref, Date().addingTimeInterval(4), false)
        // Out of sight, scrolled away from the screen's own zones, or a scroll runs that may take it out of sight: the layout is asked to bring it into view (a
        // scroll that runs is given a new aim), and the window comes forward and the frame shows when that is over (`finishFocusBeyondTheEdge`), so that nothing
        // keeps the machine busy while the windows glide. The frame shows at once where the zone will stand when the layout can say so.
        let scrolls = onReachBeyondTheEdge?(id) { [weak self] rect in
            self?.focusPending?.flashed = true
            (self?.flashZoneAhead ?? self?.flashZone)?(rect)
        } ?? false
        if !scrolls, !target.isParked, !isScrolling {
            // In view and nothing moves: the frame first, which the render server fades by itself; bringing the window forward may keep this
            // thread busy a while.
            focusPending = nil
            flashZone(target.rect)
            if let focusQueue { focusQueue { [windows] in windows.raise(ref) } } else { windows.raise(ref) }   // in order, off the main thread
        }
    }

    /// A zone beyond the edge that a shortcut asked for, and the window to bring forward in it once it is in view.
    private var focusPending: (zone: UUID, ref: WindowRef, until: Date, flashed: Bool)?

    /// The glide has come to its end and the zones stand where they will: the frame shows now, not when the windows are all in place.
    func showFocusFrame(in plan: [UUID: PlannedZone]) {
        guard var pending = focusPending, !pending.flashed, pending.until > Date(), let zone = plan[pending.zone], !zone.isParked else { return }   // when no frame went ahead
        pending.flashed = true
        focusPending = pending
        flashZone(zone.rect)
    }

    /// A window was sent to a zone: the layout scrolls so that the zone is in view, as it does when the focus goes to a window there (to a zone beyond the screen's edge;
    /// from beyond the edge to a zone of the screen itself, back, so that no zone beyond the edge is in view), and the window comes forward when the scroll is over,
    /// without the frame that marks a zone the focus went to. Nothing happens where no scroll is needed.
    func revealSent(_ ref: WindowRef, in zoneID: UUID) {
        guard stacks[zoneID] != nil, onReachBeyondTheEdge?(zoneID, { _ in }) == true else { return }
        chosenFocus = (zoneID, ref.id, Date().addingTimeInterval(4))
        focusedZoneID = zoneID
        onFocusMoved?()
        // It counts as flashed from the start: the zone already shows where the window went.
        focusPending = (zoneID, ref, Date().addingTimeInterval(4), true)
    }

    /// The scroll is over: if the zone the shortcut asked for is in view now, its window comes forward and its frame shows.
    func finishFocusBeyondTheEdge() {
        guard let pending = focusPending else { return }
        guard pending.until > Date() else { return focusPending = nil }
        guard let stack = stacks[pending.zone], !stack.isParked else { return }   // a scroll that follows brings it in
        focusPending = nil
        if !pending.flashed { flashZone(stack.rect) }
        if let focusQueue { focusQueue { [windows] in windows.raise(pending.ref) } } else { windows.raise(pending.ref) }
    }

    func select(_ id: CGWindowID, in stack: ZoneStack) {
        guard let ref = stack.refs[id] else { return }
        stack.activeID = id
        // It comes to the zone, then forward; the window it replaces goes to the display's edge once it covers it.
        let frame = frame(of: id, in: stack), raise = !stack.isParked
        let slid = raise && !isScrolling ? slideToFront(of: stack) : []
        let bring = { [self] in
            if !slid.contains(id) { place(ref, at: frame) }
            if raise { windows.raise(ref) }
        }
        if let placeQueue {
            placeQueue(ref.pid) { [weak self] in
                bring()
                DispatchQueue.main.async { self?.arrange(stack, except: slid) }
            }
        } else {
            bring()
            arrange(stack, except: slid)
        }
        onActivity?(stack.id)
    }

    /// Makes the island's front card the window that is really in front in the zone (restored windows are not raised,
    /// so the first one attached must not count as the active one).
    func followFrontmost(in stack: ZoneStack) {
        guard let front = windows.windowIDsFrontToBack().first(where: { stack.refs[$0] != nil }), stack.activeID != front else { return }
        stack.activeID = front
        arrange(stack)
        onActivity?(stack.id)
    }

    /// The user dragged a window out of its zone: it leaves the stack and, when the setting asks for it, glides back to the size it
    /// had before the zone took it in, kept under the pointer the way it was held (the title bar stays where it is).
    func takeOut(_ ref: WindowRef, grabbedAt pointer: CGPoint) {
        let size = originalSizes.removeValue(forKey: ref.id)
        let wasHeld = stack(containing: ref.id) != nil
        let frame = windows.frame(of: ref)
        recordRemoval(of: ref)
        unsnap(window: ref.id)   // lets go of the glide that brought the window in, so this comes after it
        guard settings.values.restoreSizeOnLeave, wasHeld, let size, let frame else { return }
        let share = frame.width > 0 ? min(max((pointer.x - frame.minX) / frame.width, 0), 1) : 0
        let target = CGRect(x: pointer.x - share * size.width, y: frame.minY, width: size.width, height: size.height)
        if let glide { glide.glide(ref, to: target) } else { windows.setFrame(target, of: ref) }
    }

    /// A window is taken out of its zone by a key: it goes to the middle of `area`, the usable area of its screen, at the size it had before the zone took
    /// it in when the setting asks for it, else at the size it has (never larger than the area).
    func remove(_ ref: WindowRef, centredIn area: CGRect) {
        let before = originalSizes.removeValue(forKey: ref.id)
        let current = windows.frame(of: ref)?.size
        recordRemoval(of: ref)
        unsnap(window: ref.id)
        let size = (settings.values.restoreSizeOnLeave ? before : nil) ?? current ?? area.size
        let fitted = CGSize(width: min(size.width, area.width), height: min(size.height, area.height))
        let target = CGRect(x: area.midX - fitted.width / 2, y: area.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
        if let glide { glide.glide(ref, to: target) } else { windows.setFrame(target, of: ref) }
    }

    // MARK: Undo

    /// The changes the person made, the last one at the end; a few are kept.
    private var changes: [WindowChange] = []
    private static let mostChanges = 20
    private var undoing = false

    private func record(_ change: WindowChange) {
        guard !undoing, !placementOnly() else { return }
        changes.append(change)
        if changes.count > Self.mostChanges { changes.removeFirst() }
        onWindowChange?(change)
    }

    private func title(of ref: WindowRef) -> String { windows.title(of: ref) ?? apps.app(pid: ref.pid)?.name ?? "" }

    /// The name the island's card of a window in a zone carries: the app's name, plus the title when the zone holds several windows of the app.
    func shownName(of id: CGWindowID) -> String? {
        stack(containing: id)?.tabs.first { $0.id == id }.map { $0.displayName.isEmpty ? $0.appName : $0.displayName }
    }

    // MARK: Closing, hiding, minimizing and quitting (the buttons of a card in the island)

    func close(_ ref: WindowRef) { windows.close(ref) }
    func minimize(_ ref: WindowRef) { windows.minimize(ref) }
    func hide(_ ref: WindowRef) { apps.hide(pid: ref.pid) }
    func quit(_ ref: WindowRef) { apps.quit(pid: ref.pid) }

    /// The card's window leaves its zone and stands in the middle of its screen (as by the key that takes a window out); the window itself stays open.
    func removeFromZone(_ ref: WindowRef) {
        guard let stack = stack(containing: ref.id), let area = usableAreaOf(stack.rect) else { return }
        remove(ref, centredIn: area)
    }

    // MARK: Enlarging

    /// How long a window stays enlarged: it goes back to its zone then, whatever else happens.
    static let enlargedTime: TimeInterval = 15
    private var enlarged: (window: WindowRef, zone: UUID, end: DispatchWorkItem)?

    /// The focused window of a zone grows to fill the usable area of its screen less the layout's margin round its edges; it stays in its zone. Again for the same window, or for another one, the
    /// enlarged window goes back to its zone first.
    func enlargeFocused() {
        guard let ref = focusedWindowCached() else { return }
        enlarge(ref)
    }

    /// The same for a window of a zone that is known (a double click on its card in the island).
    func enlarge(_ ref: WindowRef) {
        guard !placementOnly(), let stack = stack(containing: ref.id), !stack.isParked, let usable = usableAreaOf(stack.rect) else { return }
        let margin = edgeMarginOf(stack.rect), area = usable.insetBy(dx: margin, dy: margin)
        let again = enlarged?.window.id == ref.id
        endEnlargement()
        guard !again else { return }
        let end = DispatchWorkItem { [weak self] in self?.endEnlargement() }
        enlarged = (ref, stack.id, end)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.enlargedTime, execute: end)
        windows.raise(ref)
        if let glide { glide.glide(ref, to: area) } else { windows.setFrame(area, of: ref) }
        record(.init(kind: .enlarged, window: ref, title: shownName(of: ref.id) ?? title(of: ref), zone: stack.id, zoneBefore: stack.id, frameBefore: nil))
    }

    /// The enlarged window goes back to the size and place of its zone.
    func endEnlargement() {
        guard let held = enlarged else { return }
        forgetEnlargement()
        onEnlargementEnd?()
        guard let stack = stacks[held.zone], stack.refs[held.window.id] != nil else { return }
        if let glide { glide.glide(held.window, to: stack.rect) } else { placeLater(held.window, at: stack.frame) }
    }

    private func forgetEnlargement() {
        guard let held = enlarged else { return }
        enlarged = nil
        held.end.cancel()
        changes.removeAll { $0.kind == .enlarged && $0.window.id == held.window.id }
    }

    private func recordRemoval(of ref: WindowRef) {
        guard let stack = stack(containing: ref.id) else { return }
        let near = memory.index(ofWindow: ref.id).map { memory.neighbours(ofSlot: $0) }
        record(.init(kind: .removed, window: ref, title: shownName(of: ref.id) ?? title(of: ref), zone: stack.id, zoneBefore: stack.id, frameBefore: nil,
                     slotBefore: near?.before, slotAfter: near?.after))
    }

    /// Undoes the last change that can still be undone (a window that is gone, or a zone that is, is skipped). False when there is none.
    @discardableResult
    func undoLast() -> Bool {
        while let change = changes.popLast() {
            guard windows.frame(of: change.window) != nil else { continue }
            undoing = true
            defer { undoing = false }
            if change.kind == .enlarged {
                guard enlarged?.window.id == change.window.id else { continue }
                endEnlargement()
            } else if let zone = change.zoneBefore, stacks[zone] != nil {
                snap(change.window, into: zone)
                putBack(change, inZone: zone)
            } else if change.kind == .added, change.zoneBefore == nil {
                unsnap(window: change.window.id)
                if let frame = change.frameBefore {
                    if let glide { glide.glide(change.window, to: frame) } else { windows.setFrame(frame, of: change.window) }
                }
            } else {
                continue
            }
            return true
        }
        return false
    }

    /// A window put back in a zone by an undo takes the place it had among the zone's slots (the cards, open or not), not the end of them.
    private func putBack(_ change: WindowChange, inZone zone: UUID) {
        guard change.slotBefore != nil || change.slotAfter != nil, let slot = memory.index(ofWindow: change.window.id) else { return }
        memory.moveSlot(slot, between: change.slotBefore, and: change.slotAfter)
        sortTabs(of: zone)
    }

    /// The windows of the zone stand in the order of their slots.
    private func sortTabs(of zone: UUID) {
        guard let stack = stacks[zone] else { return }
        let place = { (tab: ZoneStack.Tab) in self.memory.index(ofWindow: tab.id) ?? Int.max }
        stack.tabs = stack.tabs.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
        stack.refreshNames()
    }

    /// Takes a window out of its zone for good (the window itself stays open).
    func unsnap(window id: CGWindowID) {
        guard !placementOnly() else { return }
        pulledOut.insert(id)
        memory.forget(window: id)
        removeFromStack(window: id)
    }

    /// Why the last window of an app left its zone, for the card that stands for the app in the island.
    private(set) var absences: [String: WindowAbsence] = [:]

    private func app(of ref: WindowRef) -> String? { apps.app(pid: ref.pid)?.bundleID }

    /// A slot of a zone was put in the place of another one (a card of the island was dragged): the windows of the zone stand in the new order.
    func moveSlot(_ i: Int, toPlaceOf j: Int, inZone zone: UUID) {
        memory.moveSlot(i, toPlaceOf: j)
        sortTabs(of: zone)
    }

    /// The slot of an app that is not open was carried to another zone: it comes back there, when the app opens.
    func moveSlot(_ i: Int, toZone zone: UUID) {
        memory.setZone(ofSlot: i, to: zone)
        onActivity?(zone)
    }

    /// The window went away or must wait: leave the zone but keep the memory slot so it can come back.
    func release(window id: CGWindowID) {
        if let ref = stacks.values.lazy.compactMap({ $0.refs[id] }).first, let bundleID = app(of: ref) {
            absences[bundleID] = apps.isHidden(pid: ref.pid) ? .hidden : (windows.isMinimized(ref) ? .minimized : .closed)
        }
        memory.unbind(window: id)
        removeFromStack(window: id)
    }

    /// Removes a window from the live stack only; the memory is the caller's business. Nothing is brought to the
    /// front: the system decides what is revealed, and the island's front card follows the focus. The zone tells it at once.
    func removeFromStack(window id: CGWindowID) {
        if enlarged?.window.id == id { forgetEnlargement() }   // it left its zone: nothing to go back to
        glide?.cancel(id)
        slide?.drop([id])
        for stack in stacks.values where stack.refs[id] != nil {
            stack.refs[id] = nil
            stack.tabs.removeAll { $0.id == id }
            stack.refreshNames()
            stack.mru.removeAll { $0 == id }
            if stack.activeID == id {
                // The island shows the window that was in front before this one; the window itself is not raised.
                stack.activeID = stack.mru.first { stack.refs[$0] != nil } ?? stack.tabs.last?.id
                arrange(stack)
            }
            onActivity?(stack.id)
        }
    }

    // MARK: Keeping in step with the system

    /// Picks up title changes of the front tab of each zone: one Accessibility call per zone, not per window, so
    /// a hung app cannot stall the main thread for long. Other tabs catch up when they come to the front.
    func syncTitles() {
        guard !placementOnly() else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // A window whose app was slow to give its title is left alone for a few seconds: asking every half second keeps an app busy that has no time for it.
        let asked = stacks.values.compactMap { stack in stack.activeID.flatMap { id in stack.refs[id].map { (stack: stack, id: id, ref: $0) } } }
            .filter { slowTitles[$0.id].map { now >= $0 } ?? true }
        guard let focusQueue else { return apply(titles: asked.map { ($0.stack, $0.id, windows.title(of: $0.ref)) }) }
        // Off the main thread, one round at a time: an app that is slow to answer must not hold the app.
        guard !askingTitles else { return }
        askingTitles = true
        focusQueue { [self] in
            var slow: [CGWindowID] = []
            let titles = asked.map { item -> (ZoneStack, CGWindowID, String?) in
                let began = CFAbsoluteTimeGetCurrent()
                let title = windows.title(of: item.ref)
                if CFAbsoluteTimeGetCurrent() - began > 0.1 { slow.append(item.id) }
                return (item.stack, item.id, title)
            }
            DispatchQueue.main.async { [self] in
                askingTitles = false
                let now = ProcessInfo.processInfo.systemUptime
                slowTitles = slowTitles.filter { $0.value > now }   // closed windows must not stay in the list
                slow.forEach { slowTitles[$0] = now + 5 }
                if !placementOnly() { apply(titles: titles) }
            }
        }
    }

    private var askingTitles = false
    private var slowTitles: [CGWindowID: TimeInterval] = [:]

    private func apply(titles: [(ZoneStack, CGWindowID, String?)]) {
        for (stack, id, answer) in titles {
            guard stack.activeID == id, let i = stack.tabs.firstIndex(where: { $0.id == id }) else { continue }   // it came and went meanwhile
            let tab = stack.tabs[i], title = answer ?? tab.appName
            guard title != tab.title else { continue }
            stack.tabs[i].title = title
            stack.refreshNames()
            memory.updateTitle(ofWindow: tab.id, to: title)
        }
    }

    /// If the user switched to a stacked window some other way (Cmd-Tab, Dock), follow it.
    func followFocus() {
        guard !placementOnly() else { return }
        guard let focusQueue else { return follow(windows.focusedWindow()) }
        // One question at a time; one that is asked meanwhile is asked once more when the answer to this one is in.
        if askingFocus { askAgain = true; return }
        askingFocus = true
        focusQueue { [self] in
            let focused = windows.focusedWindow()
            DispatchQueue.main.async { [self] in
                askingFocus = false
                if !placementOnly() { follow(focused) }
                if askAgain { askAgain = false; followFocus() }
            }
        }
    }

    /// The window that leaves the front of its zone, while the scroll that is to slide it out is asked for.
    @ObservationIgnored private(set) var leaving: CGWindowID?

    private func follow(_ focused: WindowRef?) {
        // A zone a shortcut brings into view counts as focused from the moment the layout starts to scroll to it.
        if let chosen = chosenFocus, chosen.until < Date() || focused?.id == chosen.window { chosenFocus = nil }
        let wasFocused = focusedZoneID
        focusedZoneID = focusPending.flatMap { $0.flashed && $0.until > Date() ? $0.zone : nil } ?? chosenFocus?.zone ?? focused.flatMap { stack(containing: $0.id)?.id }
        // The island and the Dock bands follow this; without it only their timers would.
        if focusedZoneID != wasFocused { onFocusMoved?() }
        // Only a focus that has just moved there asks for the scroll: a window the user scrolled away from keeps the focus without
        // the layout scrolling back to it.
        let moved = focused?.id != lastFocusedID
        lastFocusedID = focused?.id
        lastFocused = focused
        guard let focused, let stack = stack(containing: focused.id) else { return }
        let switches = stack.activeID != focused.id && !focusIsStale(focused.id, in: stack)
        let old = stack.activeID
        if switches { stack.activeID = focused.id }
        // A zone in view that a scroll brings in whole: the scroll slides the two windows while it glides. Otherwise the zone's own slide does.
        var scrolls = false
        if moved, !isScrolling {
            if switches, !stack.isParked {
                leaving = old
                scrolls = onReachBeyondTheEdge?(stack.id, { _ in }) == true
                leaving = nil
            }
            if !scrolls { onFocusBeyondTheEdge?(stack.id) }
        }
        guard switches else { return }
        // A window that came forward by itself (the app was brought to the front, the Dock was clicked) was waiting at the display's edge: it comes to its zone.
        if !scrolls { arrange(stack) }
        onActivity?(stack.id)
    }
}
