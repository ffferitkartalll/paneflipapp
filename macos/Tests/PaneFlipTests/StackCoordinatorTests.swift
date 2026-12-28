import XCTest
import CoreGraphics
import PaneFlipCore

final class StackCoordinatorTests: XCTestCase {
    private var windows: FakeWindowSystem!
    private var memory: StackMemory!
    private var coordinator: StackCoordinator!
    private var settings: AppSettings!

    override func setUp() {
        windows = FakeWindowSystem()
        memory = StackMemory(store: MemoryDocumentStore())
        settings = AppSettings(storage: StubSettingsStorage())
        coordinator = StackCoordinator(windows: windows, memory: memory, settings: settings, apps: FakeApps())
    }

    /// Two neighbours widened by 4 pt overlap at the edge. Which one wins must not depend on set order.
    func testDropOnTheEdgeBetweenZonesGoesToTheZoneThatHoldsThePoint() {
        for _ in 0..<30 {   // fresh ids every time, so the set order differs
            let left = UUID(), right = UUID()
            coordinator.apply(zones: [left: CGRect(x: 0, y: 0, width: 100, height: 100),
                                      right: CGRect(x: 100, y: 0, width: 100, height: 100)])
            XCTAssertEqual(coordinator.zoneID(at: CGPoint(x: 101, y: 50)), right)
            XCTAssertEqual(coordinator.zoneID(at: CGPoint(x: 99, y: 50)), left)
        }
    }

    func testPointJustOutsideAZoneStillCountsThroughTheMargin() {
        let zone = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100)])
        XCTAssertEqual(coordinator.zoneID(at: CGPoint(x: 102, y: 50)), zone)
        XCTAssertNil(coordinator.zoneID(at: CGPoint(x: 120, y: 50)))
    }

    func testAZoneThatChangedByHandGlidesItsWindowAndOneChangedOtherwiseJumps() {
        let zone = UUID(), rect = CGRect(x: 0, y: 0, width: 100, height: 100), wider = CGRect(x: 0, y: 0, width: 160, height: 100)
        coordinator.glide = WindowGlide(windows: windows, reduceMotion: { false }, background: { _ in })
        coordinator.apply(zones: [zone: rect])
        coordinator.snap(.fake(1), into: zone)
        windows.setFrame(rect, of: .fake(1))

        coordinator.glidesPlacement = true
        coordinator.apply(zones: [zone: wider])
        XCTAssertEqual(windows.frames[1], rect, "left to the glide, which has not run yet")

        coordinator.glidesPlacement = false
        coordinator.apply(zones: [zone: rect])
        XCTAssertEqual(windows.frames[1], rect, "an ordinary change puts the window at once")
    }

    func testADroppedWindowGlidesToItsZoneButARestoredOneJumps() {
        let zone = UUID(), rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        coordinator.glide = WindowGlide(windows: windows, reduceMotion: { false }, background: { _ in })
        coordinator.apply(zones: [zone: rect])
        windows.setFrame(CGRect(x: 300, y: 300, width: 50, height: 50), of: .fake(1))
        coordinator.snap(.fake(1), into: zone)
        XCTAssertNotEqual(windows.frames[1], rect, "left to the glide, which has not run yet")
        XCTAssertEqual(windows.raised, [1])
        XCTAssertEqual(coordinator.stacks[zone]?.activeID, 1)

        let slot = memory.remember(zoneID: zone, bundleID: "", title: "")
        coordinator.attach(.fake(2), toSlot: slot, raise: false)
        XCTAssertEqual(windows.frames[2], rect)
    }

    func testOnlyTheFrontWindowStandsInItsZoneTheOthersWaitAtTheEdgeOnTheirSideOfIt() {
        let zone = UUID(), rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        let left = CGRect(x: -99, y: 0, width: 100, height: 100), right = CGRect(x: 999, y: 0, width: 100, height: 100)
        let plan = [zone: PlannedZone(rect: rect, waitingLeft: left, waitingRight: right)]
        coordinator.apply(plan: plan)
        coordinator.snap(.fake(1), into: zone)
        coordinator.snap(.fake(2), into: zone)   // in front
        coordinator.apply(plan: plan)
        XCTAssertEqual(coordinator.stacks[zone]?.tabs.map(\.id), [1, 2])
        XCTAssertEqual(windows.frames[2], rect)
        XCTAssertEqual(windows.frames[1], left, "the window left of the front one waits at the left edge")

        coordinator.select(1, in: coordinator.stacks[zone]!)

        XCTAssertEqual(windows.frames[1], rect, "the window chosen comes to its zone")
        XCTAssertEqual(windows.frames[2], right, "and the one it replaces, now right of it, goes to the right edge")
    }

    func testAWindowThatKeepsItsOwnSizeWaitsWithOnePixelOnTheDisplay() {
        let zone = UUID(), rect = CGRect(x: 0, y: 0, width: 400, height: 100), edge = CGRect(x: -399, y: 0, width: 400, height: 100)
        for width in [100, 600] as [CGFloat] {
            windows.ownSizes = [1: CGSize(width: width, height: 80)]
            coordinator.apply(plan: [zone: PlannedZone(rect: rect, waitingLeft: edge, waitingRight: edge, waitingSide: .left)])
            windows.setFrame(rect, of: .fake(1))
            coordinator.snap(.fake(1), into: zone)
            coordinator.snap(.fake(2), into: zone)   // in front
            XCTAssertEqual(windows.frames[1]?.maxX, 1)
            XCTAssertEqual(windows.frames[2], rect)

            coordinator.apply(plan: [zone: PlannedZone(rect: rect.offsetBy(dx: -1000, dy: 0), frame: edge, isParked: true, waitingSide: .left)])
            XCTAssertEqual(windows.frames[1]?.maxX, 1, "in a zone out of view too")
        }
    }

    func testAWindowThatTakesItsZonesSizeWaitsAtTheWaitingPlace() {
        let zone = UUID(), rect = CGRect(x: 0, y: 0, width: 400, height: 100), edge = CGRect(x: -399, y: 0, width: 400, height: 100)
        coordinator.apply(plan: [zone: PlannedZone(rect: rect.offsetBy(dx: -1000, dy: 0), frame: edge, isParked: true, waitingSide: .left)])
        windows.setFrame(CGRect(x: 50, y: 50, width: 90, height: 90), of: .fake(1))
        coordinator.attach(.fake(1), toSlot: memory.remember(zoneID: zone, bundleID: "", title: ""), raise: false)
        coordinator.apply(plan: [zone: PlannedZone(rect: rect.offsetBy(dx: -1000, dy: 0), frame: edge, isParked: true, waitingSide: .left)])
        XCTAssertEqual(windows.frames[1], edge)
    }

    func testTheFocusGoesToTheFrontWindowOfTheZoneBesideTheFocusedOne() {
        let left = UUID(), topRight = UUID(), bottomRight = UUID()
        coordinator.apply(zones: [left: CGRect(x: 0, y: 0, width: 500, height: 800), topRight: CGRect(x: 504, y: 0, width: 496, height: 400),
                                  bottomRight: CGRect(x: 504, y: 404, width: 496, height: 396)])
        coordinator.snap(.fake(1), into: left)
        coordinator.snap(.fake(2), into: topRight)
        windows.focused = .fake(1)
        var flashed: [CGRect] = []
        coordinator.flashZone = { flashed.append($0) }

        let raisedBefore = windows.raised.count
        coordinator.focusZone(toward: .left)
        XCTAssertEqual(windows.raised.count, raisedBefore, "nothing is left of the first zone: the focus stays")
        coordinator.focusZone(toward: .right)
        XCTAssertEqual(windows.raised.last, 2)
        XCTAssertEqual(flashed, [CGRect(x: 504, y: 0, width: 496, height: 400)], "the zone it reached is highlighted: no frame travels")
        windows.focused = .fake(2)   // the app has caught up
        coordinator.followFocus()
        coordinator.focusZone(toward: .down)
        XCTAssertEqual(windows.raised.last, 2, "the zone below holds no window")
        coordinator.focusZone(toward: .left)
        XCTAssertEqual(windows.raised.last, 1)
        XCTAssertEqual(flashed.count, 2, "nothing is shown where the focus does not move")
    }

    func testTheFocusIsAskedOffTheMainThreadOneQuestionAtATime() {
        let zone = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 500, height: 800)])
        coordinator.snap(.fake(1), into: zone)
        windows.focused = .fake(1)
        var queued: [() -> Void] = []
        coordinator.focusQueue = { queued.append($0) }

        coordinator.followFocus()
        coordinator.followFocus()
        coordinator.followFocus()
        XCTAssertEqual(queued.count, 1, "the others wait for the answer")
        XCTAssertNil(coordinator.focusedZoneID, "nothing is known before the answer comes")

        queued.removeFirst()()   // the question is answered off the main thread
        let answered = expectation(description: "the answer is taken on the main thread")
        DispatchQueue.main.async { answered.fulfill() }
        wait(for: [answered], timeout: 2)
        XCTAssertEqual(coordinator.focusedZoneID, zone)
        XCTAssertEqual(queued.count, 1, "the question that came meanwhile is asked once more")
    }

    func testQuickPressesGoOnFromWhereTheLastOneWentBeforeTheAppHasCaughtUp() {
        let a = UUID(), b = UUID(), c = UUID()
        coordinator.apply(zones: [a: CGRect(x: 0, y: 0, width: 300, height: 800), b: CGRect(x: 304, y: 0, width: 300, height: 800),
                                  c: CGRect(x: 608, y: 0, width: 300, height: 800)])
        [(1, a), (2, b), (3, c)].forEach { coordinator.snap(.fake(CGWindowID($0.0)), into: $0.1) }
        windows.focused = .fake(1)   // and the app goes on saying so
        coordinator.followFocus()

        coordinator.focusZone(toward: .right)
        coordinator.focusZone(toward: .right)
        XCTAssertEqual(windows.raised.suffix(2), [2, 3], "the second press starts from the zone the first one went to")
        XCTAssertEqual(coordinator.focusedZoneID, c)
        coordinator.focusZone(toward: .left)
        XCTAssertEqual(windows.raised.last, 2)
    }

    func testASlotMovedToThePlaceOfAnotherPutsTheWindowsOfTheZoneInThatOrder() {
        let zone = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 500, height: 800)])
        for id: CGWindowID in 1 ... 3 { coordinator.snap(.fake(id), into: zone) }
        XCTAssertEqual(coordinator.stacks[zone]?.tabs.map(\.id), [1, 2, 3])
        let first = memory.index(ofWindow: 1)!, last = memory.index(ofWindow: 3)!

        coordinator.moveSlot(first, toPlaceOf: last, inZone: zone)
        XCTAssertEqual(coordinator.stacks[zone]?.tabs.map(\.id), [2, 3, 1], "the window of the slot comes after the one whose place it took")
        XCTAssertEqual(memory.records.compactMap(\.windowID), [2, 3, 1], "and so does its slot in the memory")
    }

    func testAClickOnAZoneBringsTheFocusThereUnlessItIsThereAlready() {
        let left = UUID(), right = UUID(), empty = UUID()
        let leftRect = CGRect(x: 0, y: 0, width: 500, height: 800), rightRect = CGRect(x: 504, y: 0, width: 496, height: 400)
        coordinator.apply(zones: [left: leftRect, right: rightRect, empty: CGRect(x: 504, y: 404, width: 496, height: 396)])
        coordinator.snap(.fake(1), into: left)
        coordinator.snap(.fake(2), into: right)
        windows.focused = .fake(1)
        coordinator.followFocus()
        var flashed: [CGRect] = []
        coordinator.flashZone = { flashed.append($0) }

        coordinator.focus(zone: left)
        XCTAssertTrue(flashed.isEmpty, "the focus is in that zone already")
        coordinator.focus(zone: empty)
        XCTAssertTrue(flashed.isEmpty, "a zone with no window has nothing to focus")
        coordinator.focus(zone: right)
        XCTAssertEqual(windows.raised.last, 2)
        XCTAssertTrue(flashed.isEmpty, "a click on a zone shows no frame: the zone takes the focus at once")
        XCTAssertEqual(coordinator.focusedZoneID, right, "the highlight does not wait for the app to take the focus")
        coordinator.followFocus()   // the app has not caught up yet: it still says the first window has the focus
        XCTAssertEqual(coordinator.focusedZoneID, right, "an answer that is behind is not believed")
        windows.focused = .fake(2)
        coordinator.followFocus()
        XCTAssertEqual(coordinator.focusedZoneID, right)
        windows.focused = .fake(1)
        coordinator.followFocus()
        XCTAssertEqual(coordinator.focusedZoneID, left, "once seen there, the focus is read as it is")
    }

    func testQuickPressesGoOnThroughSeveralZonesBeyondTheEdge() {
        let screenZone = UUID(), first = UUID(), second = UUID()
        let here = CGRect(x: 0, y: 0, width: 1000, height: 800)
        coordinator.apply(plan: [screenZone: PlannedZone(rect: here),
                                 first: PlannedZone(rect: CGRect(x: 1000, y: 0, width: 1000, height: 800), frame: CGRect(x: 999, y: 0, width: 1000, height: 800), isParked: true),
                                 second: PlannedZone(rect: CGRect(x: 2000, y: 0, width: 1000, height: 800), frame: CGRect(x: 999, y: 0, width: 1000, height: 800), isParked: true)])
        coordinator.snap(.fake(1), into: screenZone)
        coordinator.snap(.fake(2), into: first)
        coordinator.snap(.fake(3), into: second)
        windows.focused = .fake(1)
        coordinator.followFocus()
        var asked: [UUID] = []
        coordinator.onReachBeyondTheEdge = { zone, told in asked.append(zone); told(here); return true }

        coordinator.focusZone(toward: .right)
        coordinator.focusZone(toward: .right)   // before the first scroll is over
        XCTAssertEqual(asked, [first, second], "the second press goes on from the zone the first one asked for")
    }

    func testTheFocusGoesThroughTheZonesBeyondTheEdgeBeforeItLeavesForAnotherDisplay() {
        let here = UUID(), beyond = UUID(), otherDisplay = UUID()
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        // The other display lies above the first one (a staircase); its zone starts at the first display's right edge.
        coordinator.displayOf = { $0.midY < 0 ? "second" : "first" }
        coordinator.apply(plan: [here: PlannedZone(rect: screen),
                                 beyond: PlannedZone(rect: CGRect(x: 1000, y: 0, width: 1000, height: 800), frame: CGRect(x: 999, y: 0, width: 1000, height: 800), isParked: true),
                                 otherDisplay: PlannedZone(rect: CGRect(x: 1000, y: -900, width: 1000, height: 800))])
        coordinator.snap(.fake(1), into: here)
        coordinator.snap(.fake(2), into: beyond)
        coordinator.snap(.fake(3), into: otherDisplay)
        windows.focused = .fake(1)
        coordinator.followFocus()
        var asked: [UUID] = []
        coordinator.onReachBeyondTheEdge = { zone, told in asked.append(zone); told(screen); return true }

        coordinator.focusZone(toward: .right)
        XCTAssertEqual(asked, [beyond], "the zone beyond the edge of this display comes before the zone of the display beside it")
    }

    func testPressesBackAndForthWhileTheLayoutScrollsEndOnTheLastZoneAskedFor() {
        let screenZone = UUID(), first = UUID(), second = UUID()
        let here = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let beyondFrame = CGRect(x: 999, y: 0, width: 1000, height: 800)
        func plan(parked: Bool) -> [UUID: PlannedZone] {
            [screenZone: PlannedZone(rect: here),
             first: PlannedZone(rect: CGRect(x: 1000, y: 0, width: 1000, height: 800), frame: beyondFrame, isParked: parked),
             second: PlannedZone(rect: CGRect(x: 2000, y: 0, width: 1000, height: 800), frame: beyondFrame, isParked: true)]
        }
        coordinator.apply(plan: plan(parked: true))
        [(1, screenZone), (2, first), (3, second)].forEach { coordinator.snap(.fake(CGWindowID($0.0)), into: $0.1) }
        windows.focused = .fake(1)
        coordinator.followFocus()
        var asked: [UUID] = []
        coordinator.onReachBeyondTheEdge = { zone, _ in asked.append(zone); return true }
        coordinator.isScrolling = true   // the layout is on its way to the first zone
        let raisedBefore = windows.raised.count

        coordinator.focusZone(toward: .right)   // first
        coordinator.focusZone(toward: .right)   // second
        coordinator.focusZone(toward: .left)    // first again
        coordinator.focusZone(toward: .left)    // back on the screen's own zone, which the scroll is taking away
        XCTAssertEqual(asked, [first, second, first, screenZone], "every press goes on from where the last one went, whatever the scroll does")
        XCTAssertEqual(windows.raised.count, raisedBefore, "nothing is brought forward while the layout scrolls")
        XCTAssertEqual(coordinator.focusedZoneID, screenZone)

        coordinator.isScrolling = false   // it has landed, and the screen's zone is in view
        coordinator.finishFocusBeyondTheEdge()
        XCTAssertEqual(windows.raised.last, 1, "only the last zone asked for gets the focus")
    }

    func testTheFocusGoesOnToAZoneBeyondTheEdgeAndTheFrameWaitsForItToComeIntoView() {
        let screenZone = UUID(), beyond = UUID()
        let here = CGRect(x: 0, y: 0, width: 1000, height: 800), there = CGRect(x: 1000, y: 0, width: 1000, height: 800)
        coordinator.apply(plan: [screenZone: PlannedZone(rect: here), beyond: PlannedZone(rect: there, frame: CGRect(x: 999, y: 0, width: 1000, height: 800), isParked: true)])
        coordinator.snap(.fake(1), into: screenZone)
        coordinator.snap(.fake(2), into: beyond)
        windows.focused = .fake(1)
        var flashed: [CGRect] = []
        var asked: [UUID] = []
        coordinator.flashZone = { flashed.append($0) }
        let standsAt = CGRect(x: 0, y: 0, width: 1000, height: 800)
        coordinator.onReachBeyondTheEdge = { zone, told in asked.append(zone); told(standsAt); return true }

        coordinator.focusZone(toward: .left)
        XCTAssertTrue(asked.isEmpty, "nothing lies beyond the left edge")
        coordinator.focusZone(toward: .right)
        XCTAssertEqual(asked, [beyond], "the layout is asked to scroll to it")
        XCTAssertTrue(windows.raised.isEmpty || windows.raised.last != 2, "the window waits for the scroll to be over")
        XCTAssertEqual(flashed, [standsAt], "the frame shows at once where the zone will stand")

        coordinator.finishFocusBeyondTheEdge()
        XCTAssertEqual(flashed.count, 1, "still out of sight: a later scroll may bring it")
        let landed = [screenZone: PlannedZone(rect: CGRect(x: -1000, y: 0, width: 1000, height: 800)), beyond: PlannedZone(rect: here)]
        coordinator.showFocusFrame(in: landed)
        XCTAssertEqual(flashed.count, 1, "the frame went ahead: not shown again when the glide is over")
        coordinator.apply(plan: landed)
        coordinator.finishFocusBeyondTheEdge()
        XCTAssertEqual(windows.raised.last, 2)
        XCTAssertEqual(flashed.count, 1, "once: the window comes forward without a second frame")
        coordinator.finishFocusBeyondTheEdge()
        XCTAssertEqual(windows.raised.filter { $0 == 2 }.count, 1)
    }

    func testAClickOnAZoneBeyondTheEdgeAsksTheLayoutToBringItIntoView() {
        let here = UUID(), beyond = UUID()
        coordinator.apply(plan: [here: PlannedZone(rect: CGRect(x: 0, y: 0, width: 1000, height: 800)),
                                 beyond: PlannedZone(rect: CGRect(x: 1000, y: 0, width: 1000, height: 800), frame: CGRect(x: 999, y: 0, width: 1000, height: 800), isParked: true)])
        coordinator.snap(.fake(1), into: here)
        coordinator.snap(.fake(2), into: beyond)
        windows.focused = .fake(1)
        coordinator.followFocus()
        var asked: [UUID] = []
        var flashed: [CGRect] = []
        coordinator.flashZone = { flashed.append($0) }
        coordinator.onReachBeyondTheEdge = { zone, told in asked.append(zone); told(CGRect(x: 0, y: 0, width: 1000, height: 800)); return true }

        coordinator.focus(zone: beyond)
        XCTAssertEqual(asked, [beyond])
        XCTAssertTrue(flashed.isEmpty, "a click on a zone shows no frame")
        XCTAssertEqual(coordinator.focusedZoneID, beyond, "the highlight does not wait for the scroll")
    }

    func testAClickOnAZoneOfTheScreenWhileTheLayoutIsScrolledAwayScrollsBackBeforeTheWindowComesForward() {
        let a = UUID(), b = UUID()
        coordinator.apply(zones: [a: CGRect(x: 0, y: 0, width: 500, height: 800), b: CGRect(x: 504, y: 0, width: 496, height: 800)])
        coordinator.snap(.fake(1), into: a)
        coordinator.snap(.fake(2), into: b)
        windows.focused = .fake(1)
        coordinator.followFocus()
        var flashed: [CGRect] = []
        coordinator.flashZone = { flashed.append($0) }
        var asked: [UUID] = []
        coordinator.onReachBeyondTheEdge = { zone, _ in asked.append(zone); return true }
        let raised = windows.raised.count

        coordinator.focus(zone: b)
        XCTAssertEqual(asked, [b])
        XCTAssertEqual(windows.raised.count, raised, "the window comes forward when the layout has scrolled back")
        XCTAssertTrue(flashed.isEmpty, "a click on a zone shows no frame")
        coordinator.finishFocusBeyondTheEdge()
        XCTAssertEqual(windows.raised.last, 2)
    }

    func testGoingLeftOfTwoZonesOnTopOfEachOtherTakesTheOneThatFollowsInTheOrderOfTheZones() {
        // 1 / 2 | 3 | 4 / 5 | +1 : the order of the zones is 1, 2, 3, 4, 5, +1.
        let ids = (0 ..< 6).map { _ in UUID() }
        let rects = [CGRect(x: 0, y: 0, width: 300, height: 400), CGRect(x: 0, y: 404, width: 300, height: 396), CGRect(x: 304, y: 0, width: 300, height: 800),
                     CGRect(x: 608, y: 0, width: 300, height: 400), CGRect(x: 608, y: 404, width: 300, height: 396), CGRect(x: 912, y: 0, width: 300, height: 800)]
        var plan: [UUID: PlannedZone] = [:]
        for (i, id) in ids.enumerated() {
            plan[id] = PlannedZone(rect: rects[i], frame: i == 5 ? CGRect(x: 999, y: 0, width: 300, height: 800) : nil, isParked: i == 5, order: i)
            coordinator.apply(plan: plan)
        }
        for (i, id) in ids.enumerated() { coordinator.snap(.fake(CGWindowID(i + 1)), into: id) }
        windows.focused = .fake(6)
        coordinator.followFocus()

        coordinator.focusZone(toward: .left)
        XCTAssertEqual(windows.raised.last, 5, "from +1 the zone 5, which comes before it, not the zone 4")
        coordinator.focusZone(toward: .left)
        XCTAssertEqual(windows.raised.last, 3)
        coordinator.focusZone(toward: .left)
        XCTAssertEqual(windows.raised.last, 2, "from 3 the zone 2, which comes before it, not the zone 1")
    }

    func testUndoPutsAWindowBackWhereItWasBeforeItWasAddedOrTakenOut() {
        let first = UUID(), second = UUID()
        coordinator.apply(zones: [first: CGRect(x: 0, y: 0, width: 100, height: 100), second: CGRect(x: 100, y: 0, width: 100, height: 100)])
        var told: [WindowChange.Kind] = []
        coordinator.onWindowChange = { told.append($0.kind) }
        let spot = CGRect(x: 300, y: 300, width: 50, height: 50)
        windows.setFrame(spot, of: .fake(1))

        coordinator.snap(.fake(1), into: first)
        coordinator.snap(.fake(1), into: second)     // moved from one zone to the other
        XCTAssertEqual(coordinator.stack(containing: 1)?.id, second)
        XCTAssertTrue(coordinator.undoLast())
        XCTAssertEqual(coordinator.stack(containing: 1)?.id, first, "back in the zone it came from")
        XCTAssertTrue(coordinator.undoLast())
        XCTAssertNil(coordinator.stack(containing: 1), "out of the zone it was added to")
        XCTAssertEqual(windows.frames[1], spot, "and where it stood")
        XCTAssertFalse(coordinator.undoLast(), "nothing is left to undo")

        coordinator.snap(.fake(1), into: first)
        coordinator.remove(.fake(1), centredIn: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        XCTAssertNil(coordinator.stack(containing: 1))
        XCTAssertTrue(coordinator.undoLast())
        XCTAssertEqual(coordinator.stack(containing: 1)?.id, first, "a window taken out returns to its zone")
        XCTAssertEqual(told, [.added, .added, .added, .removed], "an undo is not a change to be told or undone again")
    }

    func testUndoingATakeOutPutsTheWindowBackWhereItWasAmongTheSlotsOfTheZoneWhetherTheirAppsAreOpenOrNot() {
        let apps = FakeApps()
        apps.apps = (1...4).map { AppInfo(pid: pid_t($0), bundleID: "app.\($0)", name: "App \($0)") }
        let coordinator = StackCoordinator(windows: windows, memory: memory, settings: settings, apps: apps)
        let zone = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100)])
        let window = { (id: CGWindowID) in WindowRef.fake(id, pid: pid_t(id)) }
        coordinator.snap(window(1), into: zone)
        coordinator.snap(window(2), into: zone)
        memory.remember(zoneID: zone, bundleID: "app.closed", title: "")   // an app of the zone that is not open, between 2 and 3
        coordinator.snap(window(3), into: zone)
        coordinator.snap(window(4), into: zone)
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let cards = { self.memory.slots(inZone: zone).map(\.windowID) }
        let order: [CGWindowID?] = [1, 2, nil, 3, 4]
        XCTAssertEqual(cards(), order)

        for id in CGWindowID(1)...4 {
            coordinator.remove(window(id), centredIn: area)
            XCTAssertTrue(coordinator.undoLast())
            XCTAssertEqual(cards(), order, "window \(id) is back between the slots it stood between")
            XCTAssertEqual(coordinator.stack(containing: id)?.tabs.map(\.id), [1, 2, 3, 4], "and among the open windows")
        }
    }

    func testAnEnlargedWindowKeepsTheMarginOfTheLayoutRoundTheScreensEdges() {
        let zone = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 10, y: 10, width: 100, height: 80)])
        coordinator.usableAreaOf = { _ in CGRect(x: 0, y: 0, width: 200, height: 100) }
        coordinator.edgeMarginOf = { _ in 10 }
        coordinator.snap(.fake(1), into: zone)
        windows.focused = .fake(1)
        coordinator.enlargeFocused()
        XCTAssertEqual(windows.frames[1], CGRect(x: 10, y: 10, width: 180, height: 80))
    }

    func testAnEnlargedWindowStaysInItsZoneUntilAnotherIsEnlargedOrItIsUndone() {
        let first = UUID(), second = UUID(), area = CGRect(x: 0, y: 0, width: 200, height: 100)
        let zones = [first: CGRect(x: 0, y: 0, width: 100, height: 100), second: CGRect(x: 100, y: 0, width: 100, height: 100)]
        coordinator.apply(zones: zones)
        coordinator.usableAreaOf = { _ in area }
        coordinator.snap(.fake(1), into: first)
        coordinator.snap(.fake(2), into: second)
        let home1 = coordinator.stacks[first]!.frame, home2 = coordinator.stacks[second]!.frame

        windows.focused = .fake(1)
        coordinator.enlargeFocused()
        XCTAssertEqual(windows.frames[1], area)
        XCTAssertEqual(coordinator.stack(containing: 1)?.id, first, "it is not taken out of its zone")
        coordinator.apply(zones: zones)
        XCTAssertEqual(windows.frames[1], area, "a refresh of the zones leaves it alone")

        windows.focused = .fake(2)
        coordinator.enlargeFocused()
        XCTAssertEqual(windows.frames[1], home1, "the first goes back when another is enlarged")
        XCTAssertEqual(windows.frames[2], area)
        XCTAssertTrue(coordinator.undoLast())
        XCTAssertEqual(windows.frames[2], home2)
        XCTAssertTrue(coordinator.undoLast())
        XCTAssertNil(coordinator.stack(containing: 2), "the enlargement is gone from the list: the next one is the adding of the window")
    }

    func testTheButtonsOfACardCloseMinimizeHideAndQuit() {
        let zone = UUID(), apps = FakeApps()
        coordinator = StackCoordinator(windows: windows, memory: memory, settings: settings, apps: apps)
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100)])
        coordinator.snap(.fake(1), into: zone)
        let ref = coordinator.stacks[zone]!.refs[1]!
        coordinator.close(ref)
        coordinator.minimize(ref)
        coordinator.hide(ref)
        coordinator.quit(ref)
        XCTAssertEqual(windows.closed, [1])
        XCTAssertTrue(windows.minimized.contains(1))
        XCTAssertTrue(apps.hidden.contains(ref.pid))
        XCTAssertEqual(apps.quitPIDs, [ref.pid])
        coordinator.usableAreaOf = { _ in CGRect(x: 0, y: 0, width: 1000, height: 800) }
        coordinator.removeFromZone(ref)
        XCTAssertNil(coordinator.stack(containing: 1), "the delete button takes the window out of its zone")
    }

    func testSnapRemembersTheWindowAndUnsnapForgetsIt() {
        let zone = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100)])
        coordinator.snap(.fake(1), into: zone)
        XCTAssertEqual(memory.records.count, 1)
        XCTAssertEqual(coordinator.stacks[zone]?.tabs.map(\.id), [1])

        coordinator.unsnap(window: 1)
        XCTAssertTrue(memory.records.isEmpty)
        XCTAssertEqual(coordinator.stacks[zone]?.tabs.count, 0)
    }

    func testLeavingTheStackRaisesNoOtherWindow() {
        let zone = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100)])
        coordinator.snap(.fake(1), into: zone)
        coordinator.snap(.fake(2), into: zone)
        let raisedBefore = windows.raised.count

        coordinator.release(window: 2)

        XCTAssertEqual(windows.raised.count, raisedBefore)
        XCTAssertEqual(coordinator.stacks[zone]?.tabs.map(\.id), [1])
    }

    func testAClosedWindowLeavingItsZoneIsToldAtOnce() {
        let zone = UUID(), other = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100), other: CGRect(x: 100, y: 0, width: 100, height: 100)])
        coordinator.snap(.fake(1), into: zone)
        coordinator.snap(.fake(2), into: zone)
        coordinator.snap(.fake(3), into: other)
        coordinator.stacks[zone]?.activeID = 2
        var told: [UUID] = []
        coordinator.onActivity = { told.append($0) }

        coordinator.release(window: 2)

        XCTAssertEqual(told, [zone], "its zone, and only its zone, shows the change (the window list)")
        XCTAssertEqual(coordinator.stacks[zone]?.activeID, 1, "the window before it is in front")
    }

    func testAnIgnoredAppIsNeverSnappedAndLetGoWhenItJoinsTheList() {
        let apps = FakeApps()
        apps.apps = [AppInfo(pid: 100, bundleID: "free", name: "Free"), AppInfo(pid: 200, bundleID: "other", name: "Other")]
        let settings = AppSettings(storage: StubSettingsStorage())
        let coordinator = StackCoordinator(windows: windows, memory: memory, settings: settings, apps: apps)
        let zone = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100)])
        coordinator.snap(.fake(1, pid: 100), into: zone)
        coordinator.snap(.fake(2, pid: 200), into: zone)

        settings.values.ignoredApps = ["free"]
        coordinator.releaseIgnoredApps()

        XCTAssertEqual(coordinator.stacks[zone]?.tabs.map(\.id), [2], "its window leaves the zone")
        coordinator.snap(.fake(3, pid: 100), into: zone)
        XCTAssertEqual(coordinator.stacks[zone]?.tabs.map(\.id), [2], "and a new one is not taken in")
    }

    func testAWindowPulledOutOfItsZoneGetsItsOwnSizeBack() {
        let zone = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100)])
        windows.setFrame(CGRect(x: 300, y: 300, width: 600, height: 400), of: .fake(1))

        coordinator.snap(.fake(1), into: zone)
        XCTAssertEqual(windows.frames[1]?.size, CGSize(width: 100, height: 100), "the zone sized it")

        // Dragged away: the window now stands at 500, 200 and the pointer holds it a quarter of the way along.
        windows.setFrameDirectly(CGRect(x: 500, y: 200, width: 100, height: 100), of: 1)
        coordinator.takeOut(.fake(1), grabbedAt: CGPoint(x: 525, y: 210))

        XCTAssertEqual(windows.frames[1], CGRect(x: 375, y: 200, width: 600, height: 400), "its own size, still held a quarter along")
        XCTAssertNil(coordinator.stack(containing: 1))
    }

    func testTheSizeStaysTheZonesWhenTheSettingIsOff() {
        let settings = AppSettings(storage: StubSettingsStorage())
        settings.values.restoreSizeOnLeave = false
        let coordinator = StackCoordinator(windows: windows, memory: memory, settings: settings, apps: FakeApps())
        let zone = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100)])
        windows.setFrame(CGRect(x: 300, y: 300, width: 600, height: 400), of: .fake(1))
        coordinator.snap(.fake(1), into: zone)

        coordinator.takeOut(.fake(1), grabbedAt: CGPoint(x: 525, y: 210))

        XCTAssertEqual(windows.frames[1]?.size, CGSize(width: 100, height: 100))
        XCTAssertNil(coordinator.stack(containing: 1), "it still leaves the zone")
    }

    func testACardClickInAZoneWithoutTheFocusGivesItTheFocusWithThatWindow() {
        let zone = UUID(), other = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100), other: CGRect(x: 100, y: 0, width: 100, height: 100)])
        coordinator.snap(.fake(1), into: zone)
        coordinator.snap(.fake(3), into: other)
        coordinator.snap(.fake(4), into: other)
        coordinator.stacks[zone]?.activeID = 1
        coordinator.stacks[other]?.activeID = 3
        windows.focused = .fake(1)
        coordinator.followFocus()

        coordinator.clickSelect(4, in: coordinator.stacks[other]!)

        XCTAssertEqual(coordinator.stacks[other]?.activeID, 4, "the window of the card is the zone's front one")
        XCTAssertEqual(coordinator.focusedZoneID, other, "and the zone has the focus")
    }

    // MARK: A swipe the fingers lead

    func testWithStageManagerADroppedWindowIsOnlyPlacedAndNothingElseHappens() {
        let zone = UUID(), rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        coordinator.apply(zones: [zone: rect])
        coordinator.snap(.fake(1), into: zone)   // held and remembered before Stage Manager was switched on
        let before = memory.records

        coordinator.placementOnly = { true }
        windows.setFrame(CGRect(x: 300, y: 300, width: 50, height: 50), of: .fake(2))
        coordinator.snap(.fake(2), into: zone)
        XCTAssertEqual(windows.frames[2], rect, "sized and placed by the zone")
        XCTAssertEqual(memory.records, before, "nothing is remembered")
        XCTAssertEqual(coordinator.stacks[zone]?.tabs.map(\.id), [1], "nothing is held")

        coordinator.unsnap(window: 1)
        XCTAssertEqual(memory.records, before, "and nothing remembered is changed")
        windows.setFrame(.zero, of: .fake(1))
        coordinator.clickSelect(1, in: coordinator.stacks[zone]!)
        coordinator.apply(zones: [zone: rect])
        XCTAssertEqual(windows.frames[1], .zero, "held windows are not moved either")
    }

    func testACardClickBringsTheWindowForwardAtOnceAndTheGridLocksIt() {
        let zone = UUID()
        coordinator.apply(zones: [zone: CGRect(x: 0, y: 0, width: 100, height: 100)])
        [1, 2, 3].forEach { coordinator.snap(.fake($0), into: zone) }
        let stack = coordinator.stacks[zone]!
        windows.focused = .fake(3)
        coordinator.followFocus()

        coordinator.clickSelect(1, in: stack)
        XCTAssertEqual(stack.activeID, 1)
        XCTAssertEqual(windows.raised.last, 1)
        coordinator.followFocus()   // the focus has not caught up yet
        XCTAssertEqual(stack.activeID, 1, "the window left is not followed back")
    }

    func testACardClickInAnotherZoneBringsItsWindowForward() {
        let left = UUID(), right = UUID()
        coordinator.apply(zones: [left: CGRect(x: 0, y: 0, width: 100, height: 100), right: CGRect(x: 100, y: 0, width: 100, height: 100)])
        coordinator.snap(.fake(1), into: left)
        [2, 3].forEach { coordinator.snap(.fake($0), into: right) }
        windows.focused = .fake(1)
        coordinator.followFocus()

        coordinator.clickSelect(2, in: coordinator.stacks[right]!)
        XCTAssertEqual(coordinator.stacks[right]?.activeID, 2)
        XCTAssertEqual(coordinator.focusedZoneID, right)
        XCTAssertEqual(windows.raised.last, 2)
    }

    private let slideRect = CGRect(x: 100, y: 0, width: 200, height: 100)
    private let slideEdge = CGRect(x: -199, y: 0, width: 200, height: 100)
    private let warps = FakeWindowWarps()

    /// A zone with window 2 in front and window 1 waiting at the left edge.
    private func slidingZone(allowed: Bool = true) -> UUID {
        let zone = UUID()
        coordinator.apply(plan: [zone: PlannedZone(rect: slideRect, waitingLeft: slideEdge, waitingRight: slideEdge)])
        coordinator.snap(.fake(1), into: zone)
        coordinator.snap(.fake(2), into: zone)
        windows.setFrame(slideEdge, of: .fake(1))
        windows.setFrame(slideRect, of: .fake(2))
        let screen = ScreenInfo(key: "1", name: "1", size: CGSize(width: 1000, height: 600), cocoaFrame: CGRect(x: 0, y: 0, width: 1000, height: 600),
                                cocoaVisibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 600), axVisible: CGRect(x: 0, y: 0, width: 1000, height: 600))
        coordinator.slide = ZoneSlide(warps: warps, frames: { [windows] ids in windows!.frames.filter { ids.contains($0.key) } }, screen: { _ in screen },
                                      metronome: { _, _ in }, isAllowed: { allowed })
        return zone
    }

    private var warped: Set<CGWindowID> { Set((warps.last ?? []).map(\.window)) }

    func testBringingAnotherWindowForwardSlidesBoth() {
        let zone = slidingZone()
        coordinator.select(1, in: coordinator.stacks[zone]!)
        XCTAssertEqual(warped, [1, 2])
        XCTAssertEqual(windows.frames[1], slideEdge, "the payload moves them, not a window call")
        coordinator.apply(plan: [zone: PlannedZone(rect: slideRect, waitingLeft: slideEdge, waitingRight: slideEdge)])
        XCTAssertEqual(windows.frames[1], slideEdge, "left alone while it slides")
    }

    func testTheFrontWindowGoneSlidesOnlyTheComingOne() {
        _ = slidingZone()
        coordinator.removeFromStack(window: 2)
        XCTAssertEqual(warped, [1])
    }

    /// A window is minimized or an app opened and the Dock has no room left, then the icons that are not running go: the zones stay as they are, so no window is written and a slide goes on.
    func testADockThatFillsUpAndShrinksAgainTouchesNoWindow() {
        let repository = LayoutRepository(store: MemoryDocumentStore()), zone = repository.addLayout(for: "1|d1").strip.zoneIDs[0]
        let planner = ZonePlanner(layouts: repository, settings: settings, viewport: StripViewport())
        let display = CGRect(x: 0, y: 0, width: 1680, height: 1050)
        func dock(_ width: CGFloat) {
            let tray = DockArea.reserved(CGRect(x: (1680 - width) / 2, y: 980, width: width, height: 60), strip: 66, orientation: "bottom", onDisplay: display)
            let area = DockArea.excluding(tray, from: CGRect(x: 0, y: 30, width: 1680, height: 954), orientation: "bottom", onDisplay: display, slack: 0.5)
            coordinator.apply(plan: planner.plan(on: [ScreenInfo(key: "1|d1", name: "1", size: display.size, cocoaFrame: display, cocoaVisibleFrame: area, axVisible: area)]))
        }
        dock(1590)
        [1, 2].forEach { coordinator.snap(.fake($0), into: zone) }
        dock(1590)   // window 1 waits at the edge, window 2 stands in the zone
        let screen = ScreenInfo(key: "1", name: "1", size: display.size, cocoaFrame: display, cocoaVisibleFrame: display, axVisible: display)
        coordinator.slide = ZoneSlide(warps: warps, frames: { [windows] ids in windows!.frames.filter { ids.contains($0.key) } }, screen: { _ in screen },
                                      metronome: { _, _ in }, isAllowed: { true })
        coordinator.removeFromStack(window: 2)   // minimized: the other window of the zone comes in
        let frames = windows.frames, calls = windows.setCalls + windows.positionCalls
        for width in [1590, 1638, 1686, 1100] as [CGFloat] {
            dock(width)
            XCTAssertEqual(windows.frames, frames, "a Dock \(width) wide")
            XCTAssertEqual(windows.setCalls + windows.positionCalls, calls, "a Dock \(width) wide")
            XCTAssertEqual(warped, [1], "the slide goes on with a Dock \(width) wide")
        }
    }

    func testADeclinedSlideAndAScrollPlaceAsBefore() {
        let zone = slidingZone(allowed: false)
        coordinator.select(1, in: coordinator.stacks[zone]!)
        XCTAssertEqual(windows.frames[1], slideRect)
        XCTAssertEqual(windows.frames[2], slideEdge)
        coordinator.isScrolling = true
        coordinator.select(2, in: coordinator.stacks[zone]!)
        XCTAssertEqual(windows.frames[2], slideRect)
        XCTAssertTrue(warps.sent.isEmpty)
    }

    /// Chosen in Mission Control (a click, Return): the system brings it forward while it is open. It takes its zone at once, the focus read later slides
    /// nothing, and the very next change of window slides again.
    func testAChoiceInMissionControlDoesNotSlideAndTheNextChangeDoes() {
        _ = slidingZone()
        coordinator.exposesZone = true
        windows.focused = .fake(1)
        coordinator.exposesZone = false
        XCTAssertEqual(windows.frames[1], slideRect)
        XCTAssertEqual(windows.frames[2], slideEdge)
        coordinator.followFocus()
        XCTAssertTrue(warps.sent.isEmpty)
        windows.focused = .fake(2)   // Command+Tab at once
        coordinator.followFocus()
        XCTAssertEqual(warped, [1, 2])
    }

    func testMissionControlClosedWithoutAChoiceHoldsNothingBack() {
        _ = slidingZone()
        windows.focused = .fake(2)
        coordinator.exposesZone = true
        coordinator.exposesZone = false
        XCTAssertEqual(windows.frames[1], slideEdge)
        windows.focused = .fake(1)
        coordinator.followFocus()
        XCTAssertEqual(warped, [1, 2])
    }
}
