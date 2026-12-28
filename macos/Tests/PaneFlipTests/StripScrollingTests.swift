import AppKit
import XCTest
import CoreGraphics
import PaneFlipCore

/// The planner, the scroller and the coordinator together, on a 1000 × 500 screen with a quarter-screen area on its right.
/// The windows: 1 (behind) and 3 (in front) in the screen's zone, 2 waiting in the area.
final class StripScrollingTests: XCTestCase {
    private let screenZone = UUID(), areaZone = UUID()
    private let key = "display|d1"
    private var repository: LayoutRepository!
    private var settings: AppSettings!
    private var viewport: StripViewport!
    private var planner: ZonePlanner!
    private var screens: FakeScreens!
    private var windows: FakeWindowSystem!
    private var coordinator: StackCoordinator!
    private var stage: FakeScrollStage!
    private var reduceMotion = false
    private var clock = 0.0
    private var frames: [() -> Bool] = []

    private var refresher: Refresher!

    private func screen(_ key: String, x: CGFloat = 0) -> ScreenInfo {
        let frame = CGRect(x: x, y: 0, width: 1000, height: 500)
        return ScreenInfo(key: key, name: "Screen", size: frame.size, cocoaFrame: frame, cocoaVisibleFrame: frame, axVisible: frame)
    }

    override func setUp() {
        repository = LayoutRepository(store: MemoryDocumentStore())
        let layout = repository.addLayout(for: key)
        var strip = layout.strip
        strip.root = .leaf(screenZone)
        strip.trailing = [Overflow(width: 0.25, root: .leaf(areaZone))]
        repository.setStrip(strip, ofLayout: layout.id, key: key)
        var values = SettingsValues()
        values.gap = 0
        values.edgeMargin = 0
        let storage = StubSettingsStorage()
        storage.saved = values
        settings = AppSettings(storage: storage)
        viewport = StripViewport()
        planner = ZonePlanner(layouts: repository, settings: settings, viewport: viewport)
        screens = FakeScreens()
        screens.infos = [screen(key)]
        screens.pointerCocoa = CGPoint(x: 500, y: 250)
        windows = FakeWindowSystem()
        coordinator = StackCoordinator(windows: windows, memory: StackMemory(store: MemoryDocumentStore()), settings: settings, apps: FakeApps())
        refresher = Refresher()
        refresher.onRefresh = { [unowned self] in coordinator.apply(plan: planner.plan(on: screens.infos)) }
        refresher.onRefresh()
        coordinator.snap(.fake(1), into: screenZone)
        coordinator.snap(.fake(3), into: screenZone)   // in front
        coordinator.stacks[areaZone]?.refs[2] = .fake(2)
        coordinator.stacks[areaZone]?.activeID = 2
        stage = FakeScrollStage()
        stage.clock = { [unowned self] in clock }
    }

    private func scroller(busy: Bool = false) -> StripScroller {
        StripScroller(screens: screens, planner: planner, viewport: viewport,
                      coordinator: coordinator, mover: WindowMover(windows: windows, background: { $0() }),
                      stage: stage, metronome: { [unowned self] _, tick in frames.append(tick) }, refresher: refresher,
                      reduceMotion: { [unowned self] in reduceMotion }, isBusy: { busy }, now: { [unowned self] in clock })
    }

    private func key(_ code: UInt16, _ text: String = "") -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: text,
                         charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
    }

    /// `count` frames of the display, `step` seconds apart.
    private func run(_ count: Int, step: Double = 1.0 / 120) {
        for _ in 0 ..< count {
            clock += step
            frames = frames.filter { $0() }
        }
    }

    /// Past the time the pictures take to go (asked after the windows have been put).
    private func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.15)) }

    /// Until the stage has been told to finish `count` times (a slow machine takes longer than `settle` waits), at most three seconds.
    private func settle(untilFinished count: Int) {
        let limit = Date().addingTimeInterval(3)
        while stage.finished < count, Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    }

    /// A screen with nothing placed on it: no window in any zone.
    private func emptyTheZones() {
        for stack in coordinator.stacks.values {
            stack.refs = [:]
            stack.tabs = []
            stack.activeID = nil
        }
    }

    func testAZoneBeyondTheEdgeWaitsWithOnePixelOnTheScreen() {
        let plan = planner.plan(on: screens.infos)
        XCTAssertEqual(plan[screenZone], PlannedZone(rect: CGRect(x: 0, y: 0, width: 1000, height: 500), waitingLeft: CGRect(x: 999, y: 0, width: 1000, height: 500),
                                                     waitingRight: CGRect(x: 999, y: 0, width: 1000, height: 500), waitingSide: .right, number: 1))
        XCTAssertEqual(plan[areaZone]?.rect, CGRect(x: 1000, y: 0, width: 250, height: 500))
        XCTAssertEqual(plan[areaZone]?.frame, CGRect(x: 999, y: 4, width: 250, height: 500), "each zone waits a little lower than the one before it")
        XCTAssertEqual(plan[areaZone]?.isParked, true)
        XCTAssertEqual(plan[areaZone]?.waitingSide, .right)
        XCTAssertEqual(plan[areaZone]?.number, 1, "numbered from the screen outwards, as the zone is shown")
    }

    func testEachZonesWindowsWaitAtTheNearestSideOrElseTheFreeOne() {
        let layout = repository.activeLayout(for: key)!
        repository.setStrip(StripLayout(root: LayoutPreset.custom(rows: 1, columns: 2).root), ofLayout: layout.id, key: key)
        func places() -> [[CGFloat?]] {
            planner.plan(on: screens.infos).values.sorted { $0.rect.minX < $1.rect.minX }.map { [$0.waitingLeft?.minX, $0.waitingRight?.minX] }
        }
        XCTAssertEqual(places(), [[-499, -499], [999, 999]])
        screens.infos.append(screen("other", x: -1000))   // beside the left edge
        XCTAssertEqual(places(), [[999, 999], [999, 999]])
    }

    /// The payload takes a window whose zone's number changed out of Mission Control and back, and its card with it.
    func testATurnKeepsEveryZonesNumberWhateverStandsOnTheOtherDisplays() {
        let other = repository.addLayout(for: "other"), otherZone = UUID()
        var strip = other.strip
        strip.root = .leaf(otherZone)
        repository.setStrip(strip, ofLayout: other.id, key: "other")
        // Below the screen and not as far left: from left to right, the turn takes the area past it.
        let frame = screens.infos[0].cocoaFrame.offsetBy(dx: 800, dy: 500)
        screens.infos.append(ScreenInfo(key: "other", name: "Other", size: frame.size, cocoaFrame: frame, cocoaVisibleFrame: frame, axVisible: frame))
        refresher.onRefresh()
        coordinator.stacks[otherZone]?.refs[9] = .fake(9)
        let exposer = FakeZoneExposer()
        let layout = LayoutMissionControl(missionControl: ZoneMissionControl(coordinator: coordinator, screens: screens, exposer: exposer), coordinator: coordinator,
                                          screens: screens, planner: planner, refresher: refresher, windows: windows, cards: FakeZoneCards(), drags: FakeCardDrags())
        layout.show()
        exposer.isHeld = true
        screens.isMissionControlActive = true
        let before = layout.zoneIDs
        _ = layout.turn(1)
        XCTAssertEqual(layout.zoneIDs, before)
    }

    /// Scrolled to its area, the screen's zone reaches over the display on the left, with its card.
    func testACardIsTakenAndDroppedOnTheDisplayThePointerIsOn() {
        let left = screen("left", x: -1000), leftZone = UUID()
        let layout = repository.addLayout(for: "left")
        var strip = layout.strip
        strip.root = .leaf(leftZone)
        repository.setStrip(strip, ofLayout: layout.id, key: "left")
        screens.infos.append(left)
        refresher.onRefresh()
        coordinator.snap(.fake(9), into: leftZone)
        let exposer = FakeZoneExposer(), cards = FakeZoneCards(), drags = FakeCardDrags()
        let grid = LayoutMissionControl(missionControl: ZoneMissionControl(coordinator: coordinator, screens: screens, exposer: exposer), coordinator: coordinator,
                                        screens: screens, planner: planner, refresher: refresher, windows: windows, cards: cards, drags: drags)
        func point(_ x: CGFloat) { (screens.pointerAX, screens.pointerCocoa) = (CGPoint(x: x, y: 150), CGPoint(x: x, y: 350)) }
        point(500)
        grid.show()
        exposer.isHeld = true
        exposer.onHeldChanged?()
        screens.isMissionControlActive = true
        _ = grid.turn(1)
        cards.shown = [2: CGRect(x: 800, y: 100, width: 100, height: 100)]
        point(850)
        drags.down?()
        point(-100)
        drags.up?()
        XCTAssertEqual(coordinator.stack(containing: 2)?.id, leftZone)

        cards.shown = [3: CGRect(x: -150, y: 100, width: 100, height: 100)]   // beyond its display's edge
        drags.down?()
        point(850)
        drags.up?()
        XCTAssertEqual(coordinator.stack(containing: 3)?.id, screenZone, "a card out of sight is not taken")
    }

    /// Without a window that leaves and comes back on the display that scrolled, WindowManager keeps its cards laid out where they were.
    func testEveryDisplayHasMarksBeyondAllDisplaysThatMoveWithItsScroll() {
        let exposer = FakeZoneExposer(), marks = FakeDisplayMarks()
        let layout = LayoutMissionControl(missionControl: ZoneMissionControl(coordinator: coordinator, screens: screens, exposer: exposer), coordinator: coordinator,
                                          screens: screens, planner: planner, refresher: refresher, windows: windows, cards: FakeZoneCards(), drags: FakeCardDrags(), marks: marks)
        layout.show()
        XCTAssertEqual(exposer.layout.last?.windows, [900, 901])
        XCTAssertEqual(exposer.layout.last?.rect.minX, 100_000)
        exposer.isHeld = true
        exposer.onHeldChanged?()
        screens.isMissionControlActive = true
        _ = layout.turn(1)
        XCTAssertEqual(exposer.layout.last?.rect.minX, 100_000 - 250)
        XCTAssertEqual(marks.marked.count, 1)
        exposer.isHeld = false
        exposer.onHeldChanged?()
        layout.heldChanged()
        XCTAssertTrue(marks.marked.isEmpty, "gone with its Mission Control: the system's own would show them")
    }

    func testTheKeysReachTheCardsBeyondTheDisplayAndTurnIt() {
        let exposer = FakeZoneExposer(), cards = FakeZoneCards(), drags = FakeCardDrags()
        let missionControl = ZoneMissionControl(coordinator: coordinator, screens: screens, exposer: exposer)
        let layout = LayoutMissionControl(missionControl: missionControl, coordinator: coordinator, screens: screens, planner: planner, refresher: refresher,
                                          windows: windows, cards: cards, drags: drags)
        layout.show()
        exposer.isHeld = true
        exposer.onHeldChanged?()
        screens.isMissionControlActive = true

        XCTAssertEqual(layout.reachable(from: 1, toward: .right).map { $0.sorted() }, [[1, 3], [1, 2, 3]])
        layout.reach(2)
        XCTAssertEqual(viewport.offset(for: key), 250)
        layout.reach(2)
        XCTAssertEqual(viewport.offset(for: key), 250, "it shows now: nothing more")
        layout.turnBack()
        XCTAssertEqual(viewport.offset(for: key), 250, "the keys' turn is not the search's")
        XCTAssertEqual(layout.reachable(from: 2, toward: .left).map { $0.sorted() }, [[1, 2, 3], [1, 3]])
        layout.reach(1)
        XCTAssertEqual(viewport.offset(for: key), 0)
    }

    func testTheWheelTurnsTheLayoutsMissionControlAndTheLayoutStaysThere() throws {
        let exposer = FakeZoneExposer(), cards = FakeZoneCards(), drags = FakeCardDrags()
        let missionControl = ZoneMissionControl(coordinator: coordinator, screens: screens, exposer: exposer)
        let layout = LayoutMissionControl(missionControl: missionControl, coordinator: coordinator, screens: screens, planner: planner, refresher: refresher,
                                          windows: windows, cards: cards, drags: drags)
        var settle: (() -> Void)?
        layout.settle = { settle = $0 }
        XCTAssertFalse(layout.turn(1), "not open")
        layout.show()
        XCTAssertEqual(exposer.layout.map(\.rect.minX), [0, 1000], "the zone beyond the edge is held too, out of sight")
        let bar = try XCTUnwrap(layout.bar), top = bar.screen.axVisible.minY + bar.top
        XCTAssertEqual(exposer.layout.map(\.rect.minY), [top, top], "the search bar takes its room under the zones")
        XCTAssertEqual(exposer.layout.map(\.rect.maxY), Array(repeating: top + bar.height - bar.room, count: 2))
        exposer.isHeld = true
        exposer.onHeldChanged?()
        screens.isMissionControlActive = true
        XCTAssertTrue(layout.turn(1))
        XCTAssertEqual(exposer.layout.map(\.rect.minX), [-250, 750])
        XCTAssertEqual(viewport.offset(for: key), 250, "the desktop is there already: a window chosen now has nothing left to scroll")
        XCTAssertEqual(coordinator.places(of: areaZone)[2]?.minX, 750, "told with the layout: where the windows are put")
        // The card of window 3 is carried from the screen's zone to the zone of the area.
        cards.shown = [3: CGRect(x: 100, y: 100, width: 100, height: 100)]
        screens.pointerAX = CGPoint(x: 150, y: 150)
        drags.down?()
        screens.pointerAX = CGPoint(x: 800, y: 150)
        drags.up?()
        XCTAssertEqual(coordinator.stack(containing: 3)?.id, areaZone)
        settle?()
        XCTAssertEqual(exposer.layout.map { $0.windows.sorted() }, [[1], [2, 3]])
        // The search: the cards that do not match are dimmed, the match is framed, Return chooses it, Escape ends it.
        let display = FakeSearchDisplay(), dimmer = FakeDimmer(), source = FakeCardSource()
        source.cards = [screenZone: [source.card(1, "Notes")], areaZone: [source.card(2, "Mail"), source.card(3, "Report")]]
        let search = LayoutSearch(layout: layout, source: source, screens: screens, cards: cards, dimmer: dimmer, shown: display, appName: { _ in "" })
        search.begin()
        XCTAssertTrue(display.isShown, "the bar is there before anything is typed")
        search.tick(at: 0)
        XCTAssertFalse(display.progress.isEmpty, "it comes in: by itself, or with the cards")
        let told = display.progress.count
        search.tick(at: 0)
        XCTAssertEqual(display.progress.count, told, "a card at rest redraws nothing")
        XCTAssertEqual([display.search?.zones, display.search?.windows], [2, 3])
        XCTAssertFalse(search.take(key(36)), "nothing typed: Return is the cards'")
        XCTAssertFalse(search.take(key(53)), "and Escape the system's")
        cards.labelFrames = [90: CGRect(x: 120, y: 190, width: 60, height: 20)]   // under window 3's card, which matches
        XCTAssertTrue(search.take(key(15, "r")))
        XCTAssertEqual(display.search?.query, "r")
        XCTAssertEqual(dimmer.dimmed, [1, 2])
        XCTAssertTrue(search.take(key(36)))
        XCTAssertEqual(cards.clicks, [CGPoint(x: 150, y: 150)])
        display.isEditing = true
        XCTAssertTrue(search.take(key(123)))
        XCTAssertEqual(display.edited, [123], "while searching the arrows are the field's")
        XCTAssertTrue(search.take(key(53)))
        XCTAssertEqual(display.search?.query, "")
        XCTAssertEqual(dimmer.dimmed, [])
        exposer.isHeld = false
        exposer.onHeldChanged?()
        layout.released()
        XCTAssertEqual(viewport.offset(for: key), 250)
        // Four fingers: the layout is readied, and the Dock holding it at the gesture's start opens it for the app too.
        screens.isMissionControlActive = false
        missionControl.canArm = true
        layout.ready()
        XCTAssertTrue(layout.armLead())
        XCTAssertEqual(exposer.readiedZones, 2)
        exposer.isHeld = true
        exposer.onHeldChanged?()
        layout.heldChanged()
        screens.isMissionControlActive = true
        layout.unready()
        XCTAssertTrue(layout.isOpen)
    }

    func testAZoneBeyondTheEdgeIsToldWhereItWillStandAfterTheScroll() {
        let screen = screens.infos[0]
        let predicted = planner.rect(of: areaZone, at: 250, on: screen, among: screens.infos)
        XCTAssertNotNil(predicted)
        viewport.set(250, for: screen.key)
        XCTAssertEqual(planner.plan(on: screens.infos)[areaZone]?.rect, predicted, "the rectangle the plan gives once it has scrolled there")
    }

    func testTheMarginKeepsTheZonesAwayFromTheEdgesOfTheScreen() {
        let bare = planner.plan(on: screens.infos)[screenZone]?.rect
        settings.values.edgeMargin = 20

        let rect = planner.plan(on: screens.infos)[screenZone]?.rect

        // Every screen of the strip has its margin on all four sides, the screen's own too, an area lying beyond it or not.
        XCTAssertEqual(rect, bare.map { CGRect(x: $0.minX + 20, y: $0.minY + 20, width: $0.width - 40, height: $0.height - 40) })
    }

    func testScrollingBringsTheAreaInAndTakesTheScreensZoneToTheLeft() {
        viewport.set(250, for: key)
        let plan = planner.plan(on: screens.infos)
        XCTAssertEqual(plan[areaZone]?.rect, CGRect(x: 750, y: 0, width: 250, height: 500))
        XCTAssertEqual(plan[areaZone]?.isParked, false)
        XCTAssertEqual(plan[screenZone]?.rect.minX, -250)
        XCTAssertEqual(plan[screenZone]?.isParked, false, "still partly on the screen")
    }

    func testADisplayOnTheRightSendsWaitingWindowsToTheLeftAndBothSidesTakeTheAreaAway() {
        screens.infos = [screen(key), screen("other|d1", x: 1000)]
        XCTAssertEqual(planner.plan(on: screens.infos)[areaZone]?.frame.maxX, 1)
        screens.infos = [screen(key), screen("other|d1", x: 1000), screen("third|d1", x: -1000)]
        XCTAssertNil(planner.plan(on: screens.infos)[areaZone], "no place to wait: the area does not exist on this screen")
    }

    func testTheFocusGoingToAWindowBeyondTheEdgeScrollsToIt() {
        let scroller = scroller()
        XCTAssertFalse(scroller.reveal(zone: screenZone), "a zone in view needs no scroll")
        XCTAssertFalse(scroller.reveal(zone: UUID()), "nor one that is not there")

        XCTAssertTrue(scroller.reveal(zone: areaZone))
        XCTAssertTrue(coordinator.isScrolling)
        XCTAssertTrue(scroller.reveal(zone: areaZone), "it stands in view where the scroll goes: a scroll runs, and the frame is told at once")
    }

    /// A screen of two zones (the line at 40 %) with three whole screens beyond its right edge, the first of two zones (the line in the middle): the scroll
    /// stops at 0, 1000, 2000 and 3000, the screens, and not at the lines between zones.
    private func setUpZoneLines() -> UUID {
        let rightOfScreen = UUID(), rightOfArea = UUID()
        var strip = repository.activeLayout(for: key)!.strip
        strip.root = .split(id: UUID(), sideBySide: true, ratio: 0.4, first: .leaf(screenZone), second: .leaf(rightOfScreen))
        strip.trailing = [Overflow(width: 1, root: .split(id: UUID(), sideBySide: true, ratio: 0.5, first: .leaf(areaZone), second: .leaf(rightOfArea))),
                          Overflow(width: 1, root: .leaf(UUID())), Overflow(width: 1, root: .leaf(UUID()))]
        repository.setStrip(strip, ofLayout: repository.activeLayout(for: key)!.id, key: key)
        refresher.onRefresh()
        return rightOfArea
    }

    func testTheScrollGoesFromOneScreenToTheNextAndNotToTheLinesBetweenZones() {
        _ = setUpZoneLines()
        let scroller = scroller()

        var stops: [CGFloat] = []
        for _ in 0 ..< 4 {
            scroller.scroll(toward: .right)
            for _ in 0 ..< 4 { run(60); settle() }
            stops.append(viewport.offset(for: key))
        }
        XCTAssertEqual(stops, [1000, 2000, 3000, 3000], "a whole screen at a time, however the zones are split; not past the end")

        var back: [CGFloat] = []
        for _ in 0 ..< 4 {
            scroller.scroll(toward: .left)
            for _ in 0 ..< 4 { run(60); settle() }
            back.append(viewport.offset(for: key))
        }
        XCTAssertEqual(back, [2000, 1000, 0, 0], "and the same stops on the way back")
    }

    func testPressesWhileAScrollLandsAreNotLostAndGoOnWhenItIsOver() {
        _ = setUpZoneLines()
        let scroller = scroller()

        XCTAssertTrue(scroller.scroll(toward: .right))
        run(60)   // the pictures have glided to the first stop: the windows land, the pictures have not given way yet
        XCTAssertTrue(scroller.scroll(toward: .right), "a press while it lands waits for the landing, it is not dropped")
        XCTAssertTrue(scroller.scroll(toward: .right))
        XCTAssertEqual(viewport.offset(for: key), 1000)

        for _ in 0 ..< 4 { settle(); run(60) }
        XCTAssertEqual(viewport.offset(for: key), 3000, "both went on from there, one stop each")
    }

    func testAGlideTellsOnlyThePresentersAndDoesNotLayTheZonesOut() {
        _ = setUpZoneLines()
        let scroller = scroller()
        var layouts = 0
        refresher.onRefresh = { layouts += 1 }

        XCTAssertTrue(scroller.scroll(toward: .right))
        run(5)   // gliding, not landed yet

        XCTAssertGreaterThan(refresher.presenterRefreshes, 0, "the notches give way")
        XCTAssertEqual(layouts, 0, "laying out asks the window server about every screen while it moves the windows")
    }

    func testFingersTakeOverAScrollThatAKeyStartedWhileItGlides() {
        _ = setUpZoneLines()
        let scroller = scroller()

        XCTAssertTrue(scroller.scroll(toward: .right))   // a key: the next stop, a glide of its own
        run(12)
        let glidingAt = stage.shifts.last ?? 0
        XCTAssertLessThan(glidingAt, 0)

        XCTAssertTrue(scroller.beginLed(), "two fingers come down: the glide is theirs, nothing has to be waited for")
        let shifts = stage.shifts.count
        run(60)
        XCTAssertEqual(stage.shifts.count, shifts, "it waits for the fingers")
        scroller.moveLed(by: -30, at: 1.0)
        run(40)   // the pictures catch up with the fingers, one step a frame
        XCTAssertEqual(stage.shifts.last ?? 0, glidingAt - 30, accuracy: 0.001, "the layout follows them from where it was")
        scroller.endLed()
        for _ in 0 ..< 4 { settle(); run(60) }
        let nearest = ([0, 1000, 2000, 3000] as [CGFloat]).min { abs($0 - (30 - glidingAt)) < abs($1 - (30 - glidingAt)) }
        XCTAssertEqual(viewport.offset(for: key), nearest, "and comes to rest at the stop nearest to where they let go")
    }

    func testFingersTakeOverAScrollWhileItLandsAndGoOnFromWhereItCameToRest() {
        _ = setUpZoneLines()
        let scroller = scroller()

        XCTAssertTrue(scroller.scroll(toward: .right))
        run(60)   // the glide is over: the windows are being put in their places
        XCTAssertEqual(viewport.offset(for: key), 1000)
        let finished = stage.finished

        XCTAssertTrue(scroller.beginLed(), "two fingers come down while it lands: no waiting for the pictures to give way")
        XCTAssertEqual(stage.kept, 1, "the pictures stay on the stage")
        scroller.moveLed(by: -60, at: 0)
        run(40)   // the pictures catch up with the fingers, one step a frame
        XCTAssertEqual(stage.shifts.last, -1060, "they follow the fingers from the stop it came to (1000), 60 points on")
        scroller.endLed()
        for _ in 0 ..< 4 { settle(); run(60) }
        XCTAssertEqual(viewport.offset(for: key), 1000, "and come to rest at the nearest stop")
        XCTAssertEqual(stage.finished, finished + 1, "the pictures gave way once, after the second scroll")
    }

    func testAPressWhileAScrollLandsStartsTheNextScrollAtOnce() {
        _ = setUpZoneLines()
        let scroller = scroller()

        XCTAssertTrue(scroller.scroll(toward: .right))
        run(60)
        let shifts = stage.shifts.count
        XCTAssertTrue(scroller.scroll(toward: .right), "the key is pressed while it lands")
        run(10)
        XCTAssertGreaterThan(stage.shifts.count, shifts, "the pictures are on their way to the next stop already")
        XCTAssertEqual(stage.kept, 1)
        for _ in 0 ..< 4 { settle(); run(60) }
        XCTAssertEqual(viewport.offset(for: key), 2000)
    }

    func testKeysAndWheelStepOneStopEachInEitherDirectionWhateverTheScrollIsDoing() {
        _ = setUpZoneLines()   // stops at 0, 1000, 2000 and 3000
        let scroller = scroller()

        // Before the pictures are there, while they glide, while it lands (the glide over, the windows being written): none is lost.
        XCTAssertTrue(scroller.scroll(toward: .right))        // 1000
        XCTAssertTrue(scroller.scroll(toward: .right))        // 2000
        XCTAssertTrue(scroller.scroll(toward: .left))         // back to 1000, turned round before anything has moved
        run(8)
        XCTAssertTrue(scroller.scroll(toward: .right))        // 2000 again, from where the pictures are
        XCTAssertTrue(scroller.scroll(toward: .right))        // 3000
        run(80)                                               // it lands at 3000
        XCTAssertTrue(scroller.scroll(toward: .left), "while it lands: the next scroll starts at once, back one stop")
        XCTAssertTrue(scroller.scroll(toward: .left))
        for _ in 0 ..< 5 { settle(); run(60) }
        XCTAssertEqual(viewport.offset(for: key), 1000, "3000, one stop back, one more: 1000")
    }

    func testAPressWithNoStopBeyondIsNotKeptForLater() {
        let scroller = scroller()
        XCTAssertTrue(scroller.scroll(toward: .right))   // the only stop beyond the screen
        run(60)
        XCTAssertFalse(scroller.scroll(toward: .right), "nothing further that way, nothing to wait for")
        for _ in 0 ..< 4 { settle(); run(60) }
        XCTAssertEqual(viewport.offset(for: key), 250)
    }

    func testRevealingAZoneBringsItsWholeScreenIn() {
        _ = setUpZoneLines()
        let scroller = scroller()

        XCTAssertTrue(scroller.reveal(zone: areaZone))
        for _ in 0 ..< 4 { run(60); settle() }
        XCTAssertEqual(viewport.offset(for: key), 1000, "the screen that holds it, whatever the lines between zones")
    }

    func testWithRestsAtTheLinesAZoneCutByAnEdgeIsBroughtInWholeAndOneInViewStaysWhereItIs() {
        _ = setUpZoneLines()
        settings.values.scrollStopsAtZones = true
        viewport.set(400, for: key)   // the right zone of the screen stands at the left edge; the first zone of the next screen is cut by the right edge
        refresher.onRefresh()
        let scroller = scroller()
        let inView = repository.activeLayout(for: key)!.strip.root.leafIDs[1]

        XCTAssertFalse(scroller.reveal(zone: inView), "all in view: no scroll, not back to its screen either")
        XCTAssertTrue(scroller.reveal(zone: areaZone))
        run(60); settle()
        XCTAssertEqual(viewport.offset(for: key), 500, "the nearest rest that shows the whole zone")
        XCTAssertFalse(scroller.reveal(zone: areaZone), "it shows now: nothing more")
    }

    func testRevealingAFarAreaScrollsStraightToIt() {
        let far = UUID()
        var strip = repository.activeLayout(for: key)!.strip
        strip.trailing.append(Overflow(width: 0.5, root: .leaf(far)))
        repository.setStrip(strip, ofLayout: repository.activeLayout(for: key)!.id, key: key)
        refresher.onRefresh()
        let scroller = scroller()

        XCTAssertTrue(scroller.reveal(zone: far))
        run(60); settle()

        XCTAssertEqual(viewport.offset(for: key), 750, "straight to the area that holds the zone, in one scroll")
        XCTAssertFalse(scroller.reveal(zone: far), "it shows now: nothing more")
    }

    func testAShortcutThatFollowsQuicklyGivesTheRunningScrollANewAim() {
        let far = UUID()
        var strip = repository.activeLayout(for: key)!.strip
        strip.trailing.append(Overflow(width: 0.5, root: .leaf(far)))
        repository.setStrip(strip, ofLayout: repository.activeLayout(for: key)!.id, key: key)
        refresher.onRefresh()
        let scroller = scroller()

        XCTAssertTrue(scroller.reveal(zone: areaZone))
        XCTAssertTrue(scroller.reveal(zone: far), "the scroll that runs heads for the next zone at once, it does not wait for the landing")
        for _ in 0 ..< 4 { run(60); settle() }

        XCTAssertEqual(viewport.offset(for: key), 750, "one scroll to the second zone")
    }

    func testAShortcutBackToAZoneOfTheScreenGivesTheRunningScrollANewAimToo() {
        let scroller = scroller()

        var stands: [CGRect] = []
        XCTAssertTrue(scroller.reveal(zone: areaZone))
        XCTAssertTrue(scroller.reveal(zone: screenZone, standsAt: { stands.append($0) }), "the scroll that runs turns back at once, it does not wait for the landing")
        XCTAssertEqual(stands.count, 1, "and the frame is told where the zone will stand")
        XCTAssertTrue(scroller.reveal(zone: screenZone, standsAt: { stands.append($0) }), "a zone that stands in view where the scroll goes is told at once too")
        XCTAssertEqual(stands.count, 2)
        for _ in 0 ..< 4 { run(60); settle() }
        XCTAssertEqual(viewport.offset(for: key), 0)

        XCTAssertTrue(scroller.reveal(zone: areaZone))
        run(8)   // somewhere in the glide
        XCTAssertTrue(scroller.reveal(zone: screenZone), "also in the middle of the glide")
        for _ in 0 ..< 4 { run(60); settle() }
        XCTAssertEqual(viewport.offset(for: key), 0)
    }

    func testAScrollOfTheUsersOwnEndsWhatAFocusChangeAskedFor() {
        let far = UUID()
        var strip = repository.activeLayout(for: key)!.strip
        strip.trailing.append(Overflow(width: 0.5, root: .leaf(far)))
        repository.setStrip(strip, ofLayout: repository.activeLayout(for: key)!.id, key: key)
        refresher.onRefresh()
        let scroller = scroller()

        XCTAssertTrue(scroller.reveal(zone: far))
        scroller.scroll(toward: .left)   // the user turns it round while it runs
        for _ in 0 ..< 4 { run(60); settle() }

        XCTAssertLessThan(viewport.offset(for: key), 750, "it did not go on to the zone")
    }

    func testFingerReportsAreDrawnOncePerFrameOnTheirWayToTheFingers() {
        let scroller = scroller()
        XCTAssertTrue(scroller.beginLed())
        for _ in 0 ..< 3 { run(30); settle() }
        let drawn = stage.shifts.count
        scroller.moveLed(by: -100, at: 0)
        scroller.moveLed(by: -100, at: 0.01)
        XCTAssertEqual(stage.shifts.count, drawn, "nothing is drawn at a report")
        run(1)
        XCTAssertEqual(stage.shifts.count, drawn + 1, "one picture for the frame, whatever the number of reports")
        XCTAssertGreaterThan(stage.shifts.last ?? 0, -200, "a frame does not reach the fingers")
        run(40)
        XCTAssertEqual(stage.shifts.last ?? 0, -200, accuracy: 0.5, "and the pictures arrive")
    }

    func testTheFingersLeadTheLayoutAndItComesToRestAtTheNearestRestPosition() {
        let scroller = scroller()

        XCTAssertTrue(scroller.beginLed())
        for _ in 0 ..< 3 { run(30); settle() }   // the pictures cover the screen
        scroller.moveLed(by: -100, at: 0)
        scroller.moveLed(by: -100, at: 0.5)
        run(40)   // the pictures catch up with the fingers, one step a frame
        XCTAssertEqual(stage.shifts.last, -200, "the pictures follow the fingers: the area beyond the right edge comes in")
        scroller.moveLed(by: -50, at: 1.0)
        scroller.endLed()
        for _ in 0 ..< 4 { run(60); settle() }

        XCTAssertEqual(viewport.offset(for: key), 250, "the rest position beyond: the area is in view")
    }

    func testTheFingersCannotTakeTheLayoutPastItsFirstOrItsLastPosition() {
        let scroller = scroller()

        XCTAssertTrue(scroller.beginLed())
        for _ in 0 ..< 3 { run(30); settle() }
        scroller.moveLed(by: 300, at: 0)
        XCTAssertEqual(stage.shifts.last, 0, "nothing beyond the first position gives way")
        scroller.moveLed(by: -900, at: 0.5)
        run(40)   // the pictures catch up with the fingers, one step a frame
        XCTAssertEqual(stage.shifts.last, -250, "nor beyond the last: the area beyond the edge is just in view")
        scroller.moveLed(by: 40, at: 1.0)
        run(40)   // the pictures catch up with the fingers, one step a frame
        XCTAssertEqual(stage.shifts.last, -210, "going back is followed at once")
        scroller.endLed()
    }

    func testNewFingersTakeTheLayoutOverWhileItStillGlidesToItsRest() {
        let scroller = scroller()

        XCTAssertTrue(scroller.beginLed())
        for _ in 0 ..< 3 { run(30); settle() }
        scroller.moveLed(by: -200, at: 0)
        scroller.endLed()
        run(10)   // a little way into the glide toward the rest position beyond
        let glidingAt = stage.shifts.last
        XCTAssertNotEqual(glidingAt, 0)

        XCTAssertTrue(scroller.beginLed(), "the fingers come down again: the glide is theirs")
        let shifts = stage.shifts.count
        run(60)
        XCTAssertEqual(stage.shifts.count, shifts, "the glide waits for the fingers, it does not go on by itself")

        scroller.moveLed(by: 20, at: 1.0)
        run(40)   // the pictures catch up with the fingers, one step a frame
        XCTAssertEqual(stage.shifts.last ?? 0, (glidingAt ?? 0) + 20, accuracy: 0.001, "the layout follows them from where it was")
        scroller.moveLed(by: 400, at: 1.3)
        run(40)   // the pictures catch up with the fingers, one step a frame
        XCTAssertEqual(stage.shifts.last, 0, "taken back past where it began, it stops at the first position")
        scroller.endLed()
        for _ in 0 ..< 4 { run(60); settle() }
        run(40)   // the pictures catch up with the fingers, one step a frame
        XCTAssertEqual(viewport.offset(for: key), 0, "and comes to rest there")
    }

    func testAShortSwipeGoesBackToWhereTheLayoutWas() {
        let scroller = scroller()

        XCTAssertTrue(scroller.beginLed())
        for _ in 0 ..< 3 { run(30); settle() }
        scroller.moveLed(by: -30, at: 0)
        scroller.moveLed(by: -10, at: 0.6)
        scroller.endLed()
        for _ in 0 ..< 4 { run(60); settle() }

        XCTAssertEqual(viewport.offset(for: key), 0)
    }

    func testTheFingersMayLiftBeforeThePicturesAreOnTheStage() {
        let scroller = scroller()

        XCTAssertTrue(scroller.beginLed())
        scroller.moveLed(by: -200, at: 0)
        scroller.endLed()
        for _ in 0 ..< 5 { run(60); settle() }

        XCTAssertEqual(viewport.offset(for: key), 250)
    }

    func testTheCoordinatorAsksForTheScrollWhenTheFocusMovesToAWindow() {
        var asked: [UUID] = []
        coordinator.onFocusBeyondTheEdge = { asked.append($0) }

        windows.focused = .fake(3)
        coordinator.followFocus()
        XCTAssertEqual(asked, [screenZone], "the scroller decides: a zone of the screen asks to be brought back when the layout is scrolled away")

        windows.focused = .fake(2)
        coordinator.followFocus()
        XCTAssertEqual(asked, [screenZone, areaZone])

        coordinator.followFocus()
        coordinator.followFocus()
        XCTAssertEqual(asked, [screenZone, areaZone], "the focus staying there does not ask again: a scroll away from it is not undone")

        windows.focused = .fake(3)
        coordinator.followFocus()
        windows.focused = .fake(2)
        coordinator.followFocus()
        XCTAssertEqual(asked, [screenZone, areaZone, screenZone, areaZone], "going back to it asks again")
    }

    func testAWindowBroughtToTheFrontIsTheZonesFrontOneWhenTheScrollIsAskedFor() {
        var fronts: [CGWindowID?] = []
        coordinator.onFocusBeyondTheEdge = { [unowned self] in fronts.append(coordinator.stacks[$0]?.activeID) }

        windows.focused = .fake(1)   // behind 3 in its zone
        coordinator.followFocus()

        XCTAssertEqual(fronts, [1], "the scroll takes the windows with the new one in front")
    }

    func testAScrollThatBringsAZoneInSlidesTheNewWindowInAndTheOldOneOut() {
        let scroller = scroller()
        var leaving: [CGWindowID?] = []
        coordinator.onReachBeyondTheEdge = { [unowned self] _, _ in
            leaving.append(coordinator.leaving)
            return scroller.scroll(toward: .right, on: screens.infos[0])
        }
        windows.focused = .fake(1)   // behind 3 in its zone
        coordinator.followFocus()

        XCTAssertEqual(leaving, [3])
        XCTAssertNil(coordinator.leaving)
        XCTAssertEqual(stage.begun.last?.first { $0.ref.id == 3 }?.to, coordinator.stacks[screenZone]?.waitingRight)
        XCTAssertEqual(stage.begun.last?.first { $0.ref.id == 1 }?.from, coordinator.stacks[screenZone]?.waitingLeft)
    }

    func testTheFocusGoingToAZoneOfTheScreenScrollsBackSoNoZoneBeyondTheEdgeIsInView() {
        let scroller = scroller()
        XCTAssertTrue(scroller.reveal(zone: areaZone))
        run(60); settle()
        XCTAssertEqual(viewport.offset(for: key), 250)

        XCTAssertTrue(scroller.reveal(zone: screenZone), "a zone of the screen itself, with the layout scrolled away from it")
        run(60); settle()
        XCTAssertEqual(viewport.offset(for: key), 0)
        XCTAssertFalse(scroller.reveal(zone: screenZone), "back at the screen: nothing more")
    }

    func testAParkedZoneHasNoCardsAndTakesNoDrops() {
        XCTAssertEqual(coordinator.visibleStacks.map(\.id), [screenZone], "the parked zone has no cards and takes no drops")
        XCTAssertNotNil(coordinator.zoneID(at: CGPoint(x: 500, y: 250)))
        XCTAssertNil(coordinator.zoneID(at: CGPoint(x: 1100, y: 250)))
    }

    func testTheWindowsInFrontGlideWhileTheOnesBehindWaitAtTheEdge() {
        let scroller = scroller()
        XCTAssertTrue(scroller.scroll(toward: .right))
        XCTAssertEqual(stage.begun.count, 1)
        XCTAssertEqual(Set(stage.begun.first?.map(\.ref.id) ?? []), [3, 2], "the front window of each zone, the one waiting beyond the edge too, not the one behind")
        XCTAssertEqual(stage.begun.first?.first { $0.ref.id == 2 }?.rect, CGRect(x: 1000, y: 0, width: 250, height: 500), "moved with its zone from where it stands")
        XCTAssertTrue(coordinator.isScrolling)
        XCTAssertEqual(windows.frames[1]?.minX, 999, "the window behind waits at the side nearest to its zone (a centred one: the right), as it always does")
        run(1)
        let first = stage.shifts.last ?? 0
        XCTAssertLessThan(first, 0, "the pictures set off on the very next frame")
        XCTAssertGreaterThan(first, -250, "but they glide: they did not jump to the target")
        run(40)
        XCTAssertEqual(stage.shifts.last ?? 0, -250, accuracy: 1, "and arrived")
    }

    func testTheWindowsLandExactlyWhereTheyBelongAndThePicturesGoAway() {
        let scroller = scroller()
        scroller.scroll(toward: .right)
        XCTAssertTrue(coordinator.isScrolling, "gliding")
        run(60)
        settle(untilFinished: 1)
        XCTAssertEqual(viewport.offset(for: key), 250)
        XCTAssertFalse(coordinator.isScrolling)
        XCTAssertEqual(windows.frames[3]?.minX, -250, "the front window stands in its zone")
        XCTAssertEqual(windows.frames[1]?.minX, -999, "the one behind waits at the left edge (it lies left of the front one)")
        XCTAssertEqual(windows.frames[2]?.minX, 750, "and the one that was waiting beyond the edge")
        XCTAssertEqual(stage.finished, 1, "the pictures give way once the windows are in place")
    }

    func testWindowsTheStagePutInPlaceAreNotMovedAgain() {
        stage.places = true
        refresher.onRefresh = {}   // the landing alone
        let before = windows.frames[3]
        let scroller = scroller()
        scroller.scroll(toward: .right)
        run(60)
        XCTAssertEqual(stage.landings, 1)
        XCTAssertEqual(windows.frames[3], before, "the front window is left to the stage: a second move would be taken from where the app thinks it stands")
        XCTAssertEqual(windows.frames[1]?.minX, -999, "the one behind still waits at the left edge (it lies left of the front one)")
    }

    func testAWindowThatChangedSizeWhileWaitingIsSetRightAtTheEnd() {
        let scroller = scroller()
        scroller.scroll(toward: .right)
        run(10)
        windows.setFrameDirectly(CGRect(x: 999, y: 0, width: 600, height: 300), of: 3)   // the system shrank it at the edge
        run(60)
        settle()
        XCTAssertEqual(windows.frames[3], CGRect(x: -250, y: 0, width: 1000, height: 500), "back at its size and place")
    }

    func testReducedMotionPutsTheWindowsWithoutPicturesOrGliding() {
        reduceMotion = true
        let scroller = scroller()
        scroller.scroll(toward: .right)
        settle()
        XCTAssertTrue(stage.begun.isEmpty)
        XCTAssertEqual(viewport.offset(for: key), 250)
    }

    func testAScreenWithNoWindowsStillGlides() {
        emptyTheZones()
        let scroller = scroller()
        var froms: [CGFloat?] = [], tos: [CGFloat] = []
        scroller.onGlide = { _, from, to in froms.append(from); tos.append(to) }

        XCTAssertTrue(scroller.scroll(toward: .right))

        XCTAssertEqual(tos, [250], "the frame is told at once, as it is when there are pictures")
        XCTAssertEqual(froms, [0])
        XCTAssertEqual(viewport.offset(for: key), 0, "the layout waits for the glide")
        XCTAssertTrue(coordinator.isScrolling, "the scroll keeps its pictures while the frame glides")
        XCTAssertTrue(stage.begun.isEmpty, "nothing to put on the stage")
        run(60); settle()
        XCTAssertEqual(viewport.offset(for: key), 250)
        XCTAssertFalse(coordinator.isScrolling)
    }

    func testTheFingersLeadAScreenWithNoWindowsToo() {
        emptyTheZones()
        let scroller = scroller()
        var follows: [CGFloat] = [], tos: [CGFloat] = []
        scroller.onFollow = { _, offset in follows.append(offset) }
        scroller.onGlide = { _, _, to in tos.append(to) }

        XCTAssertTrue(scroller.beginLed(), "nothing to photograph: the fingers lead at once")
        scroller.moveLed(by: -100, at: 0)
        scroller.moveLed(by: -100, at: 0.5)
        run(40)   // the pictures catch up with the fingers, one step a frame
        XCTAssertEqual(follows.last, 200, "the frame follows the fingers")
        scroller.moveLed(by: -50, at: 1.0)
        scroller.endLed()
        XCTAssertEqual(tos, [250], "and glides on to the nearest rest position")
        for _ in 0 ..< 4 { run(60); settle() }

        XCTAssertEqual(viewport.offset(for: key), 250)
        XCTAssertFalse(coordinator.isScrolling)
    }

    func testReducedMotionWithNoWindowsDoesNotGlideEither() {
        emptyTheZones()
        reduceMotion = true
        let scroller = scroller()
        var glides = 0
        scroller.onGlide = { _, _, _ in glides += 1 }
        XCTAssertFalse(scroller.beginLed(), "motion is reduced: the caller steps on lifting")
        scroller.scroll(toward: .right)
        settle()
        XCTAssertEqual(glides, 0)
        XCTAssertEqual(viewport.offset(for: key), 250)
    }

    func testTheShortcutScrollsTheScreenUnderThePointerAndBackAgain() {
        let scroller = scroller()
        scroller.scroll(toward: .left)   // nothing beyond the left edge
        run(60); settle()
        XCTAssertEqual(viewport.offset(for: key), 0)
        scroller.scroll(toward: .right)
        run(60); settle()
        XCTAssertEqual(viewport.offset(for: key), 250)
        scroller.scroll(toward: .left)
        run(60); settle()
        XCTAssertEqual(viewport.offset(for: key), 0)
    }

    private func addAreaOnTheLeft() {
        var strip = repository.activeLayout(for: key)!.strip
        strip.leading = [Overflow(width: 0.25, root: .leaf(UUID()))]
        repository.setStrip(strip, ofLayout: repository.activeLayout(for: key)!.id, key: key)
        refresher.onRefresh()
    }

    func testAShortcutPressedWhileTheScrollGlidesCarriesItOnToTheNextRestPosition() {
        addAreaOnTheLeft()
        let scroller = scroller()
        XCTAssertTrue(scroller.scroll(toward: .left))
        run(60); settle()
        XCTAssertEqual(viewport.offset(for: key), -250)

        XCTAssertTrue(scroller.scroll(toward: .right))
        run(8)   // the pictures are gliding
        XCTAssertTrue(scroller.scroll(toward: .right), "carried on to the next rest position")
        XCTAssertFalse(scroller.scroll(toward: .right), "and there is none beyond it")
        run(80); settle()
        XCTAssertEqual(viewport.offset(for: key), 250)
        XCTAssertEqual(stage.begun.count, 2, "the pictures were put up once for the two presses")
    }

    func testAShortcutThePassingWayTurnsAGlidingScrollBack() {
        addAreaOnTheLeft()
        let scroller = scroller()
        XCTAssertTrue(scroller.scroll(toward: .right))
        run(8)
        XCTAssertTrue(scroller.scroll(toward: .left), "back toward where it came from")
        run(80); settle()
        XCTAssertEqual(viewport.offset(for: key), 0)
    }

    func testNothingScrollsWhileStageManagerHoldsTheWindows() {
        let busy = self.scroller(busy: true)
        XCTAssertFalse(busy.scroll(toward: .right))
        run(60)
        XCTAssertEqual(viewport.offset(for: key), 0)
        XCTAssertTrue(stage.begun.isEmpty)
    }

    func testAScreenWithoutAreasIgnoresTheShortcut() {
        _ = repository.addLayout(for: "plain|d1")
        screens.infos = [screen("plain|d1")]
        let scroller = scroller()
        XCTAssertFalse(scroller.scroll(toward: .right, on: screens.infos[0]))
        XCTAssertEqual(viewport.offset(for: "plain|d1"), 0)
        XCTAssertTrue(stage.begun.isEmpty)
    }

    func testZonesAreNamedOneTwoThreeOnTheScreenAndMinusAndPlusBeyondTheEdges() {
        var strip = repository.layout(id: repository.layouts(for: key)[0].id, key: key)!.strip
        let left = UUID()
        strip.leading = [Overflow(root: .leaf(left))]
        XCTAssertEqual(ZoneLabel.text(of: screenZone, in: strip), "1")
        XCTAssertEqual(ZoneLabel.text(of: areaZone, in: strip), "+1")
        XCTAssertEqual(ZoneLabel.text(of: left, in: strip), "-1")
        XCTAssertEqual(ZoneLabel.text(of: UUID(), in: strip), "?")
    }

    func testAZoneFurtherOutHasASignMoreForEachScreenAndIsNumberedInItsOwnScreen() {
        let screen = UUID(), a = UUID(), b = UUID(), c = UUID(), d = UUID(), l1 = UUID(), l2 = UUID(), l3 = UUID()
        let two = LayoutNode.split(id: UUID(), sideBySide: true, ratio: 0.5, first: .leaf(a), second: .leaf(b))
        let leftTwo = LayoutNode.split(id: UUID(), sideBySide: true, ratio: 0.5, first: .leaf(l2), second: .leaf(l3))
        let strip = StripLayout(leading: [Overflow(root: .leaf(l1)), Overflow(root: leftTwo)], root: .leaf(screen),
                                trailing: [Overflow(root: two), Overflow(root: .split(id: UUID(), sideBySide: true, ratio: 0.5, first: .leaf(c), second: .leaf(d)))])
        XCTAssertEqual([a, b, c, d].map { ZoneLabel.text(of: $0, in: strip) }, ["+1", "+2", "++1", "++2"])
        XCTAssertEqual([l1, l3, l2].map { ZoneLabel.text(of: $0, in: strip) }, ["-1", "--1", "--2"], "from the screen outwards, in each screen")
    }

    // MARK: Scrolling through many areas

    func testScrollingGoesOnAreaByAreaThroughAsManyAreasAsThereAre() {
        var strip = repository.activeLayout(for: key)!.strip
        strip.trailing.append(Overflow(width: 0.5, root: .leaf(UUID())))
        repository.setStrip(strip, ofLayout: repository.activeLayout(for: key)!.id, key: key)
        let scroller = scroller()

        for expected in [250.0, 750.0] {
            XCTAssertTrue(scroller.scroll(toward: .right))
            run(60); settle()
            XCTAssertEqual(viewport.offset(for: key), CGFloat(expected), "the far edge of the next area")
        }
        XCTAssertFalse(scroller.scroll(toward: .right), "nothing more that way")
        XCTAssertTrue(scroller.scroll(toward: .left))
        run(60); settle()
        XCTAssertEqual(viewport.offset(for: key), 250)
    }
}
