import XCTest
import CoreGraphics
import PaneFlipCore

final class ZoneMissionControlTests: XCTestCase {
    private var screens: FakeScreens!
    private var coordinator: StackCoordinator!
    private var exposer: FakeZoneExposer!
    private var missionControl: ZoneMissionControl!
    private let zone = UUID()

    override func setUp() {
        screens = FakeScreens()
        coordinator = StackCoordinator(windows: FakeWindowSystem(), memory: StackMemory(store: MemoryDocumentStore()),
                                       settings: AppSettings(storage: StubSettingsStorage()), apps: FakeApps())
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100)])
        coordinator.snap(.fake(1), into: zone)
        exposer = FakeZoneExposer()
        missionControl = ZoneMissionControl(coordinator: coordinator, screens: screens, exposer: exposer)
    }

    func testTheZoneStaysInSightWhileTheDockHoldsIt() {
        exposer.isHeld = true
        exposer.onHeldChanged?()
        screens.isMissionControlActive = true
        XCTAssertTrue(coordinator.exposesZone)
        XCTAssertTrue(missionControl.isShown)
        exposer.isHeld = false
        exposer.onHeldChanged?()
        XCTAssertFalse(coordinator.exposesZone)
        XCTAssertFalse(missionControl.isShown)   // a Mission Control now is the system's own
    }

    func testARequestCountsAsShownBeforeTheDockAnswers() {
        missionControl.show(zone: zone)
        XCTAssertEqual(exposer.requests, 1)
        XCTAssertTrue(coordinator.exposesZone)
        XCTAssertTrue(missionControl.isShown)
        missionControl.show(zone: zone)   // a second press while it is on its way does nothing
        XCTAssertEqual(exposer.requests, 1)
    }

    func testAZoneBeyondTheEdgeIsShownOnlyOnceItStandsOnTheScreen() {
        var scrolledTo: [UUID] = []
        coordinator.onReachBeyondTheEdge = { id, _ in scrolledTo.append(id); return true }
        coordinator.stacks[zone]?.isParked = true
        missionControl.toggleReaching(zone: zone)
        XCTAssertEqual(scrolledTo, [zone])
        XCTAssertEqual(coordinator.focusedZoneID, zone)
        missionControl.toggleReaching(zone: zone)
        XCTAssertEqual(scrolledTo, [zone, zone], "scrolled to also when it has the focus already")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        XCTAssertEqual(exposer.requests, 0, "still beyond the edge")
        coordinator.stacks[zone]?.isParked = false
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        XCTAssertEqual(exposer.requests, 1)
    }

    func testARequestIsOverOnceTheDockLetsTheZoneGo() {
        missionControl.show(zone: zone)
        exposer.isHeld = true
        exposer.onHeldChanged?()
        XCTAssertTrue(missionControl.isShown, "held, its Mission Control on the way")
        exposer.isHeld = false
        exposer.onHeldChanged?()
        XCTAssertFalse(missionControl.isShown, "no two seconds' wait")
        missionControl.show(zone: zone)
        XCTAssertEqual(exposer.requests, 2)
    }

    func testTheShortcutAndTwoFingersDownCloseTheOpenOne() {
        exposer.isHeld = true
        exposer.onHeldChanged?()
        screens.isMissionControlActive = true
        missionControl.toggle(zone: nil)
        XCTAssertEqual(exposer.closes, 1)
        missionControl.moveLead(by: -50, at: 0)
        missionControl.moveLead(by: -50, at: 0)
        XCTAssertEqual(exposer.closes, 2, "one closing a swipe")
        XCTAssertEqual(exposer.requests, 0)
    }

    func testTheZoneWithTheFocusIsReadiedOnlyWhileTheGestureIsOnAndAllowed() {
        coordinator.focus(zone: zone)
        missionControl.prepare()
        XCTAssertNil(exposer.prepared?.rect, "the system's gesture is off")
        missionControl.canArm = true
        XCTAssertEqual(exposer.prepared?.rect, CGRect(x: 0, y: 0, width: 100, height: 100))
        XCTAssertEqual(exposer.prepared?.windows, [1])
        missionControl.isAllowed = { false }   // the editor or a grid is open
        missionControl.prepare()
        XCTAssertNil(exposer.prepared?.rect)
    }

    /// A full screen app has the display: its zones leave the plan, their stacks stay.
    func testAZoneNotInViewIsNeitherShownNorReadied() {
        coordinator.focus(zone: zone)
        missionControl.canArm = true
        coordinator.apply(plan: [:])
        missionControl.prepare()
        XCTAssertNil(exposer.prepared?.rect)
        missionControl.show(zone: zone)
        XCTAssertEqual(exposer.requests, 0)
    }

    func testTheLayoutLeavesOutADisplayWithAFullScreenApp() {
        let repository = LayoutRepository(store: MemoryDocumentStore())
        repository.addStandardLayout(for: "A|d1", named: "")
        repository.addStandardLayout(for: "B|d1", named: "")   // B's desktop has a layout, its full screen space none
        let planner = ZonePlanner(layouts: repository, settings: AppSettings(storage: StubSettingsStorage()), viewport: StripViewport())
        // "B|7" is the key of a display showing a full screen space: no desktop number.
        screens.infos = [("A|d1", 0.0), ("B|7", 1000.0)].map { key, x in
            let frame = CGRect(x: x, y: 0, width: 1000, height: 800)
            return ScreenInfo(key: key, name: key, size: frame.size, cocoaFrame: frame, cocoaVisibleFrame: frame, axVisible: frame,
                              legacyKey: key, desktopCount: 1, desktopsBefore: 0, notchWidth: 0, physicalSize: .zero)
        }
        coordinator.apply(plan: planner.plan(on: screens.infos))
        let plain = coordinator.visibleZoneIDs
        XCTAssertEqual(plain.count, 1)
        plain.forEach { coordinator.snap(.fake(2), into: $0) }
        LayoutMissionControl(missionControl: missionControl, coordinator: coordinator, screens: screens, planner: planner,
                             refresher: LayoutAppsServiceTests.Refresher(), windows: FakeWindowSystem(), cards: FakeZoneCards(), drags: FakeCardDrags()).show()
        XCTAssertEqual(exposer.layout.map(\.windows), [[2]])
        XCTAssertTrue(exposer.layout.allSatisfy { $0.rect.maxX <= 1000 })
        // With the pointer on the full screen display nothing opens, on either display.
        let requests = exposer.requests
        screens.pointerCocoa = CGPoint(x: 1500, y: 400)
        exposer.onHeldChanged?()
        missionControl.show(layout: [(rect: CGRect(x: 0, y: 0, width: 10, height: 10), windows: [2])])
        missionControl.show(zone: coordinator.visibleZoneIDs.first!)
        XCTAssertEqual(exposer.requests, requests)
    }

    func testTheSystemsGestureIsZoneOnlyJustWhileItIsOn() {
        missionControl.canArm = false   // keys and two fingers
        XCTAssertEqual(exposer.zoneOnly, false, "the system's own, as without the app")
        missionControl.canArm = true
        XCTAssertEqual(exposer.zoneOnly, true)
        missionControl.canArm = false
        XCTAssertEqual(exposer.zoneOnly, false)
        XCTAssertNil(exposer.prepared?.rect)
    }

    func testTheLayoutShowsEveryZoneAtOnceTheEmptyOnesKeepingTheirNumbers() {
        let other = UUID(), empty = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100), other: CGRect(x: 100, y: 0, width: 100, height: 100),
                                  empty: CGRect(x: 200, y: 0, width: 100, height: 100)])
        coordinator.snap(.fake(1), into: zone)
        coordinator.snap(.fake(2), into: other)
        missionControl.show(layout: [zone, other, empty].compactMap { coordinator.stacks[$0] }.map { ($0.rect, Array($0.refs.keys)) })
        XCTAssertEqual(exposer.layout.map(\.rect), [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 100, y: 0, width: 100, height: 100),
                                                       CGRect(x: 200, y: 0, width: 100, height: 100)])
        XCTAssertEqual(exposer.layout.map(\.windows), [[1], [2], []])
        XCTAssertEqual(missionControl.windows, [1, 2], "the arrow keys go over every card")
        XCTAssertTrue(missionControl.isShown)
    }

    func testOneSwipeDownClosesTheLayoutsOnce() {
        let layout = LayoutMissionControl(missionControl: missionControl, coordinator: coordinator, screens: screens,
                                          planner: ZonePlanner(layouts: LayoutRepository(store: MemoryDocumentStore()),
                                                               settings: AppSettings(storage: StubSettingsStorage()), viewport: StripViewport()),
                                          refresher: LayoutAppsServiceTests.Refresher(),
                                          windows: FakeWindowSystem(), cards: FakeZoneCards(), drags: FakeCardDrags())
        exposer.isHeld = true
        exposer.onHeldChanged?()
        screens.isMissionControlActive = true
        layout.moveLead(by: -30, at: 0)
        XCTAssertEqual(exposer.closes, 0)
        layout.moveLead(by: -30, at: 0)
        layout.moveLead(by: -60, at: 0)
        XCTAssertEqual(exposer.closes, 1, "one closing a swipe")
        layout.endLead()
        layout.moveLead(by: -50, at: 0)
        XCTAssertEqual(exposer.closes, 2)
    }

    func testTheLayoutsStayClosedWhileNoZoneHasAWindow() {
        let drags = FakeCardDrags()
        let layout = LayoutMissionControl(missionControl: missionControl, coordinator: coordinator, screens: screens,
                                          planner: ZonePlanner(layouts: LayoutRepository(store: MemoryDocumentStore()),
                                                               settings: AppSettings(storage: StubSettingsStorage()), viewport: StripViewport()),
                                          refresher: LayoutAppsServiceTests.Refresher(),
                                          windows: FakeWindowSystem(), cards: FakeZoneCards(), drags: drags)
        var opened = 0
        layout.onOpen = { opened += 1 }   // the search bar comes in with it, and only a held zone's end takes it away
        layout.toggle()
        XCTAssertEqual(opened, 0)
        XCTAssertNil(drags.down)
    }

    func testTheFingersAreTheGesturesOnlyWhileItIsOn() {
        XCTAssertFalse(missionControl.armLead(), "without the gesture the fingers lead the grid")
        missionControl.canArm = true
        XCTAssertTrue(missionControl.armLead())
        XCTAssertEqual(exposer.requests, 0, "the gesture opens it: nothing is asked")
    }

    /// Another window of the app in front, chosen while the zone is still held (`FocusWatching` tells of it): it is in the zone before Mission Control has closed.
    func testAWindowChosenWhileTheZoneIsHeldTakesItAtOnceAndTheGiveBackMovesNothing() {
        let windows = FakeWindowSystem()
        let coordinator = StackCoordinator(windows: windows, memory: StackMemory(store: MemoryDocumentStore()),
                                           settings: AppSettings(storage: StubSettingsStorage()), apps: FakeApps())
        let front = CGRect(x: 0, y: 0, width: 100, height: 100), edge = CGRect(x: -99, y: 0, width: 100, height: 100)
        coordinator.apply(plan: [zone: PlannedZone(rect: front, waitingLeft: edge, waitingRight: edge)])
        coordinator.snap(.fake(1), into: zone)
        coordinator.snap(.fake(2), into: zone)
        coordinator.exposesZone = true
        windows.focused = .fake(1)
        coordinator.followFocus()
        XCTAssertEqual(coordinator.stacks[zone]?.activeID, 1)
        XCTAssertEqual(windows.frames[1], front)
        XCTAssertEqual(windows.frames[2], edge)
        let writes = windows.setCalls + windows.positionCalls
        windows.frontToBack = [1, 2]
        coordinator.exposesZone = false
        XCTAssertEqual(windows.setCalls + windows.positionCalls, writes)
    }

    /// As Mission Control gives the windows back, the system's list is out of order for a moment: only the zone of the chosen window may change.
    func testTheGiveBackChangesOnlyTheZoneOfTheChosenWindow() {
        let windows = FakeWindowSystem()
        let coordinator = StackCoordinator(windows: windows, memory: StackMemory(store: MemoryDocumentStore()),
                                           settings: AppSettings(storage: StubSettingsStorage()), apps: FakeApps())
        let other = UUID()
        coordinator.apply(plan: [zone: PlannedZone(rect: CGRect(x: 0, y: 0, width: 100, height: 100)),
                                 other: PlannedZone(rect: CGRect(x: 200, y: 0, width: 100, height: 100))])
        for id: CGWindowID in [1, 2] { coordinator.snap(.fake(id), into: zone) }
        for id: CGWindowID in [3, 4] { coordinator.snap(.fake(id), into: other) }
        let untouched = coordinator.stacks[other]!.activeID!
        let behind: CGWindowID = untouched == 3 ? 4 : 3
        windows.frontToBack = [2, 1, untouched, behind]
        coordinator.exposesZone = true
        windows.focused = .fake(1)
        windows.frontToBack = [behind, 1, 2, untouched]
        coordinator.exposesZone = false
        XCTAssertEqual(coordinator.stacks[zone]?.activeID, 1)
        XCTAssertEqual(coordinator.stacks[other]?.activeID, untouched)
    }
}

extension ZoneMissionControlTests {
    /// A window waiting at the edge behind the front one comes to its zone when its card is chosen, and only then and only for such a window.
    func testAChosenCardsWindowWaitingAtTheEdgeIsFetchedToItsZone() {
        let zoneRect = CGRect(x: 0, y: 0, width: 100, height: 100), edge = CGRect(x: 999, y: 4, width: 100, height: 100)
        let windows = FakeWindowSystem()
        let stacked = StackCoordinator(windows: windows, memory: StackMemory(store: MemoryDocumentStore()), settings: AppSettings(storage: StubSettingsStorage()), apps: FakeApps())
        stacked.apply(plan: [zone: PlannedZone(rect: zoneRect, waitingLeft: edge, waitingRight: edge)])
        stacked.snap(.fake(1), into: zone)
        stacked.snap(.fake(2), into: zone)
        XCTAssertFalse(stacked.fetchToZone(1) {}, "no Mission Control")
        stacked.exposesZone = true
        XCTAssertFalse(stacked.fetchToZone(stacked.stacks[zone]!.activeID!) {}, "the front window stands in the zone already")
        let behind = stacked.stacks[zone]!.activeID == 2 ? CGWindowID(1) : CGWindowID(2)
        var landed = false
        XCTAssertTrue(stacked.fetchToZone(behind) { landed = true })
        XCTAssertTrue(landed, "told once it stands in its zone")
        XCTAssertEqual(windows.frames[behind], zoneRect)
        // Pressed and let go elsewhere: it is not the choice, so it goes back to the edge once Mission Control is over.
        stacked.exposesZone = false
        XCTAssertEqual(windows.frames[behind], edge)
    }
}
