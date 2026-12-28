import CoreGraphics
import Foundation
import PaneFlipCore

/// The system's Mission Control with every zone of every display's layout at once, each zone's windows laid out inside it. Opened by the layout grid
/// shortcut, a click of the wheel button and the fingers; closed as a zone's is (`ZoneMissionControl`, which holds it).
/// The wheel turns the display under the pointer to another screen of its layout, which stays there once it is closed. A card dropped on another zone
/// takes its window there; one held at a display's side edge turns that display on.
final class LayoutMissionControl: LayoutGridLeading {
    private let missionControl: ZoneMissionControl
    private let coordinator: StackCoordinator
    private let screens: ScreenProviding
    private let planner: ZonePlanner
    private let refresher: ZoneRefreshing
    private let windowSystem: WindowSystem
    private let cards: ZoneCardPointing
    private let drags: CardDragWatching
    /// Without it the system lays the cards out again at once.
    private let cardScroll: LayoutCardScroll?
    private let marks: DisplayMarking?
    /// Where the cards' scroll of a display is, every frame (`LayoutCardScroll.onShow`).
    var onFollow: ((ScreenInfo, CGFloat) -> Void)? {
        didSet { cardScroll?.onShow = onFollow }
    }
    /// The display the fingers scroll.
    private var scrubbed: ScreenInfo?
    /// The window whose card the button went down on, and where.
    private var carried: (window: CGWindowID, from: CGPoint)?
    private var turnedAtEdge: TimeInterval = 0
    /// The scroll each display shows in it, by its key: nil while it is not the layout's that is held.
    private var offsets: [String: CGFloat]?
    private var lead: CGFloat = 0
    /// The swipe in progress opened or closed it: one change a swipe.
    private var acted = false

    /// How far up the fingers go before it opens, or down before it closes.
    private static let leadDistance: CGFloat = 40

    init(missionControl: ZoneMissionControl, coordinator: StackCoordinator, screens: ScreenProviding, planner: ZonePlanner, refresher: ZoneRefreshing,
         windows: WindowSystem, cards: ZoneCardPointing, drags: CardDragWatching, gapOf: @escaping (ScreenInfo) -> CGFloat = { _ in 0 }, scroll: LayoutCardScroll? = nil,
         marks: DisplayMarking? = nil) {
        cardScroll = scroll
        self.marks = marks
        self.gapOf = gapOf
        self.windowSystem = windows
        self.cards = cards
        self.drags = drags
        self.missionControl = missionControl
        self.coordinator = coordinator
        self.screens = screens
        self.planner = planner
        self.refresher = refresher
    }

    var isOpen: Bool { offsets != nil && missionControl.isOpen }
    /// Told when it opened, when its cards changed and when it closed.
    var onOpen: (() -> Void)?
    var onChange: (() -> Void)?
    var onClose: (() -> Void)?

    private let gapOf: (ScreenInfo) -> CGFloat
    /// The search bar's display, chosen as it opens: the zones there, `height` high from `top` (below the usable area's top), are made lower by `room`, and the bar stands under them.
    private(set) var bar: (screen: ScreenInfo, top: CGFloat, height: CGFloat, room: CGFloat)?

    /// The front window of each zone in sight, where it stands itself, and the zone's room in Mission Control.
    var fronts: [(window: CGWindowID, home: CGRect, zone: CGRect)] {
        let displays = screens.screens().map { screens.flip($0.cocoaFrame) }
        return zones().compactMap { zone in
            guard displays.contains(where: { $0.contains(CGPoint(x: zone.rect.midX, y: zone.rect.midY)) }), let stack = coordinator.stacks[zone.id],
                  let window = stack.activeID, let ref = stack.refs[window], let home = windowSystem.frame(of: ref) else { return nil }
            return (window, home, zone.rect)
        }
    }

    var zoneIDs: [UUID] { zones().map(\.id) }

    /// The bar is on the display the pointer is on (else the first), where its zones are high enough for it and the gap above.
    private func placeBar(at offsets: [String: CGFloat]) {
        bar = nil
        let all = screens.screens()
        guard let screen = all.first(where: { $0.cocoaFrame.insetBy(dx: -2, dy: -2).contains(screens.pointerCocoa) }) ?? all.first,
              let (geometry, _) = planner.strip(of: screen, among: all), let offset = offsets[screen.key] else { return }
        let rects = geometry.zones(offset: offset).map(\.rect)
        guard let top = rects.map(\.minY).min(), let bottom = rects.map(\.maxY).max() else { return }
        let room = LayoutGridSearch.barHeight + gapOf(screen)
        guard bottom - top > room * 3 else { return }
        bar = (screen, top - screen.axVisible.minY, bottom - top, room)
    }

    /// What the displays showed before the search first turned one.
    private var beforeSearch: [String: CGFloat]?

    /// The search was given up: the displays show what they showed before it.
    func turnBack() {
        guard let before = beforeSearch else { return }
        beforeSearch = nil
        for screen in screens.screens() {
            guard let offset = before[screen.key] else { continue }
            if offset != offsets?[screen.key] { move(screen, to: offset) }
        }
    }

    /// Turns the display of the window's zone until the zone is in view. True when it had to.
    @discardableResult func bring(_ window: CGWindowID) -> Bool {
        let all = screens.screens()
        guard isOpen, let zone = coordinator.stack(containing: window)?.id else { return false }
        for screen in all {
            guard let (geometry, _) = planner.strip(of: screen, among: all), let offset = offsets?[screen.key],
                  let placed = geometry.zones(offset: offset).first(where: { $0.id == zone }), !placed.isOnScreen,
                  let rest = geometry.rests.filter({ rest in geometry.zones(offset: rest).contains { $0.id == zone && $0.isOnScreen } })
                    .min(by: { abs($0 - offset) < abs($1 - offset) }) else { continue }
            beforeSearch = beforeSearch ?? offsets
            move(screen, to: rest)
            return true
        }
        return false
    }

    /// The display whose strip has the window's zone, and the scroll it shows.
    private func place(of window: CGWindowID) -> (zone: UUID, screen: ScreenInfo, geometry: StripGeometry, offset: CGFloat)? {
        let all = screens.screens()
        guard isOpen, let zone = coordinator.stack(containing: window)?.id else { return nil }
        for screen in all {
            guard let (geometry, _) = planner.strip(of: screen, among: all), let offset = offsets?[screen.key],
                  geometry.zones(offset: offset).contains(where: { $0.id == zone }) else { continue }
            return (zone, screen, geometry, offset)
        }
        return nil
    }

    /// The windows the arrow keys may go to from `window` on its display, to the left or right: those in view, then those in view at each rest that way, the
    /// nearest rest first, so no screen of the layout is skipped. Only the zones' own windows: never the displays' marks.
    func reachable(from window: CGWindowID, toward direction: ZoneDirection) -> [[CGWindowID]] {
        guard let place = place(of: window) else { return [] }
        let rests = direction == .right ? place.geometry.rests.filter { $0 > place.offset + 0.5 }
                                        : place.geometry.rests.filter { $0 < place.offset - 0.5 }.reversed()
        return ([place.offset] + rests).map { rest in
            place.geometry.zones(offset: rest).filter(\.isOnScreen).compactMap { coordinator.stacks[$0.id] }.flatMap { $0.refs.keys }
        }
    }

    /// Turns the display of the window's zone to the nearest rest that shows the most of the zone (one partly in view may have its card cut off). True when it
    /// had to. Unlike `bring`, giving up a search does not undo it.
    @discardableResult func reach(_ window: CGWindowID) -> Bool {
        guard let place = place(of: window) else { return false }
        func inView(_ offset: CGFloat) -> CGFloat {
            place.geometry.zones(offset: offset).first { $0.id == place.zone }?.rect.intersection(place.screen.axVisible).width ?? 0
        }
        let rests = place.geometry.rests, most = rests.map(inView).max() ?? 0
        guard most > inView(place.offset) + 1,
              let rest = rests.filter({ inView($0) > most - 1 }).min(by: { abs($0 - place.offset) < abs($1 - place.offset) }) else { return false }
        move(place.screen, to: rest)
        return true
    }

    /// Runs `then` once the cards have come to rest, giving it what lets them go: at once when nothing moves.
    func onceStill(_ then: @escaping (@escaping () -> Void) -> Void) {
        guard let cardScroll else { return then({}) }
        cardScroll.onceStill(then)
    }

    func show() {
        guard !missionControl.isShown else { return }
        let now = current()
        placeBar(at: now)
        offsets = now
        missionControl.show(layout: shown())
        // Refused (no window in any zone, or a scroll under way): nothing would ever take the search bar away again.
        guard missionControl.isShown else {
            marks?.clear()
            return offsets = nil
        }
        watchDrags()
        onOpen?()
    }

    private func current() -> [String: CGFloat] {
        screens.screens().reduce(into: [:]) { offsets, screen in
            offsets[screen.key] = planner.strip(of: screen, among: screens.screens())?.0.clamped(planner.viewport.offset(for: screen.key))
        }
    }

    private func watchDrags() {
        drags.start(down: { [weak self] in self?.pressed() }, dragged: { [weak self] in self?.dragged() }, up: { [weak self] in self?.dropped() })
    }

    /// What the screens showed when the layout was readied for the system's gesture.
    private var readied: [String: CGFloat]?

    /// Four fingers came down: the layout is readied, so that the system's gesture opens it following them.
    func ready() {
        guard offsets == nil else { return }
        let now = current()
        readied = now
        placeBar(at: now)
        missionControl.ready(layout: shown(at: now))
    }

    /// The fingers lifted.
    func unready() {
        readied = nil
        missionControl.unready()
        if offsets == nil { marks?.clear() }
    }

    func armLead() -> Bool { missionControl.isLayoutReadied }

    /// The Dock took the zones or gave them back.
    func heldChanged() {
        if coordinator.exposesZone, offsets == nil, missionControl.isLayoutReadied, let readied {
            offsets = readied
            watchDrags()
            onOpen?()
        } else {
            released()
        }
    }

    /// The display under the pointer. What another display's layout holds beyond its edge lies there too, out of sight: no card or zone for the pointer.
    private var pointed: ScreenInfo? { screens.screens().first { $0.cocoaFrame.contains(screens.pointerCocoa) } }

    private func pressed() {
        guard isOpen, let screen = pointed else { return }
        let pointer = screens.pointerAX
        carried = cards.frames(of: windows(of: screen)).first { $0.value.contains(pointer) }.map { ($0.key, pointer) }
    }

    /// A card held at the left or right edge of a display: that display shows its next screen that way, one a second.
    private func dragged() {
        guard carried != nil, ProcessInfo.processInfo.systemUptime - turnedAtEdge > 1 else { return }
        let x = screens.pointerCocoa.x
        guard let frame = screens.screens().first(where: { $0.cocoaFrame.insetBy(dx: -1, dy: -1).contains(screens.pointerCocoa) })?.cocoaFrame,
              x <= frame.minX + 2 || x >= frame.maxX - 2 else { return }
        turnedAtEdge = ProcessInfo.processInfo.systemUptime
        _ = turn(x >= frame.midX ? 1 : -1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in self?.dragged() }   // a pointer that rests there sends nothing more
    }

    private func dropped() {
        guard let carried, isOpen else { return }
        self.carried = nil
        let pointer = screens.pointerAX
        guard let screen = pointed, hypot(pointer.x - carried.from.x, pointer.y - carried.from.y) > 5,   // else a click
              let target = zones(of: [screen]).first(where: { $0.rect.contains(pointer) })?.id,
              let from = coordinator.stack(containing: carried.window), from.id != target, let ref = from.refs[carried.window] else { return }
        coordinator.snap(ref, into: target, raise: false)   // an app brought forward would close Mission Control
        updateOnceSettled { [weak self] in self?.onChange?() }
    }

    /// Once the windows of a drop stand in their places.
    var settle: (@escaping () -> Void) -> Void = { then in DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: then) }

    /// A turn of the wheel: the display under the pointer shows the next screen of its layout that way. False while it is not open.
    func turn(_ step: Int) -> Bool {
        guard isOpen else { return false }
        let all = screens.screens()
        guard let screen = pointed, let (geometry, sides) = planner.strip(of: screen, among: all),
              !sides.isEmpty, let offset = offsets?[screen.key],
              let next = step > 0 ? geometry.rests.first(where: { $0 > offset + 0.5 }) : geometry.rests.last(where: { $0 < offset - 0.5 }) else { return true }
        move(screen, to: next)
        return true
    }

    /// The display's cards glide to the scroll `target`.
    private func move(_ screen: ScreenInfo, to target: CGFloat) {
        guard let from = offsets?[screen.key] else { return }
        let windows = windows(of: screen)
        offsets?[screen.key] = target
        guard let cardScroll else {
            onFollow?(screen, target)
            return lay()
        }
        cardScroll.glide(on: screen, windows: windows, from: from, to: target) { [weak self] in self?.lay() }
    }

    /// The cards are laid out where the displays came to rest, and the desktop under them is scrolled there too: a window chosen then only flies to its place.
    private func lay() {
        guard isOpen else { return }
        guard commit() else { return missionControl.update(layout: shown()) }
        // Told with the layout where the windows are put: the cards are laid out once, with every window in its own zone.
        let places = zones().map { coordinator.places(of: $0.id) }.reduce(into: [:]) { all, zone in all.merge(zone) { first, _ in first } }
        missionControl.update(layout: shown(), frames: places)
    }

    /// Scrolls the desktop to what the displays show. False when it already does.
    @discardableResult private func commit() -> Bool {
        let moved = (offsets ?? [:]).filter { abs($0.value - planner.viewport.offset(for: $0.key)) > 0.5 }
        guard !moved.isEmpty else { return false }
        moved.forEach { planner.viewport.set($0.value, for: $0.key) }
        refresher.refreshZones()
        return true
    }

    /// The windows moved: the Dock cannot ask where they stand now (it is told where their cards are).
    private func updateOnceSettled(_ then: @escaping () -> Void) {
        settle { [weak self] in
            guard let self, isOpen else { return }
            let refs = zones().compactMap { self.coordinator.stacks[$0.id] }.flatMap { $0.refs.values }
            missionControl.update(layout: shown(), frames: Dictionary(refs.compactMap { ref in self.windowSystem.frame(of: ref).map { (ref.id, $0) } }) { first, _ in first })
            then()
        }
    }

    /// The windows of the display's zones, but for a carried one.
    private func windows(of screen: ScreenInfo) -> [CGWindowID] {
        let all = screens.screens()
        guard let (geometry, _) = planner.strip(of: screen, among: all) else { return [] }
        return geometry.zones(offset: 0).compactMap { coordinator.stacks[$0.id] }.flatMap { $0.refs.keys }.filter { $0 != carried?.window }
    }

    /// Two fingers came down to the side: the display under the pointer follows them. False while it is not open.
    func beginScrub() -> Bool {
        guard isOpen else { return false }
        scrubbed = nil
        let all = screens.screens()
        guard let cardScroll, let screen = pointed,
              let (geometry, sides) = planner.strip(of: screen, among: all), !sides.isEmpty, let offset = offsets?[screen.key] else { return true }
        scrubbed = screen
        cardScroll.beginScrub(on: screen, windows: windows(of: screen), offset: offset, range: geometry.range)
        return true
    }

    func scrub(by delta: CGFloat, at time: TimeInterval) { if scrubbed != nil { cardScroll?.scrub(by: delta, at: time) } }

    func endScrub() {
        let all = screens.screens()
        guard let screen = scrubbed, let (geometry, _) = planner.strip(of: screen, among: all) else { return }
        scrubbed = nil
        cardScroll?.endScrub(rests: geometry.rests) { [weak self] rest in
            guard let self else { return }
            offsets?[screen.key] = rest
            lay()
        }
    }

    /// The Dock gave the zones back: the layouts stay at the screens they were closed at.
    func released() {
        guard offsets != nil, !coordinator.exposesZone else { return }
        cardScroll?.cancel()   // what was on its way arrives first
        scrubbed = nil
        guard offsets != nil else { return }
        commit()   // closed before a glide arrived
        offsets = nil
        marks?.clear()
        beforeSearch = nil
        carried = nil
        drags.stop()
        onClose?()
    }

    /// Every zone of every display's strip, display by display and in each from left to right (a number a turn does not change: the payload takes a
    /// window whose zone's number changed out of Mission Control and back), where it lies at the scroll the display shows: those beyond the edges lie out of sight, so
    /// their windows are in it from the start and a turn only moves the cards. `displays`: only of these.
    private func zones(at offsets: [String: CGFloat]? = nil, of displays: [ScreenInfo]? = nil) -> [(id: UUID, rect: CGRect)] {
        let offsets = offsets ?? self.offsets
        let all = screens.screens()
        return (displays ?? all).flatMap { screen -> [(id: UUID, rect: CGRect)] in
            guard let (geometry, _) = planner.strip(of: screen, among: all), let offset = offsets?[screen.key] else { return [] }
            return geometry.zones(offset: offset).map { zone -> (id: UUID, rect: CGRect) in
                var rect = zone.rect
                if let bar, bar.screen.key == screen.key {
                    let top = screen.axVisible.minY + bar.top, scale = (bar.height - bar.room) / bar.height
                    rect = CGRect(x: rect.minX, y: top + (rect.minY - top) * scale, width: rect.width, height: rect.height * scale)
                }
                return (zone.id, rect)
            }.sorted { ($0.rect.minX, $0.rect.minY) < ($1.rect.minX, $1.rect.minY) }
        }
    }

    private func shown(at offsets: [String: CGFloat]? = nil) -> [(rect: CGRect, windows: [CGWindowID])] {
        let shown = zones(at: offsets).map { (rect: $0.rect, windows: coordinator.stacks[$0.id].map { Array($0.refs.keys) } ?? []) }
        guard let marks, shown.contains(where: { !$0.windows.isEmpty }) else { return shown }
        // Each display's marks have a zone of their own beyond every display that moves with the display's scroll: by it the payload knows which display
        // to have laid out again, and the loader how far its cards moved (`markFrom` in both).
        let displays = screens.screens().filter { (offsets ?? self.offsets)?[$0.key] != nil }
        return shown + zip(marks.mark(displays.map(\.cocoaFrame)), displays).enumerated().map { index, mark in
            (CGRect(x: Self.markPlace - ((offsets ?? self.offsets)?[mark.1.key] ?? 0), y: CGFloat(index) * 2000, width: 1000, height: 1000), mark.0)
        }
    }

    /// Farther right than any display or strip reaches.
    private static let markPlace: CGFloat = 100_000

    func toggle() {
        if missionControl.isOpen { missionControl.close() } else { show() }
    }

    func moveLead(by up: CGFloat, at time: TimeInterval) {
        guard !acted else { return }
        let open = missionControl.isOpen
        lead = open ? min(0, lead + up) : max(0, lead + up)
        guard abs(lead) >= Self.leadDistance else { return }
        acted = true
        if open { missionControl.close() } else { show() }
    }

    func endLead() {
        lead = 0
        acted = false
    }
}
