import XCTest
import PaneFlipCore

final class DockZoneGroupsServiceTests: XCTestCase {
    private let first = UUID(), second = UUID()

    func testEveryZonesAppsAreAGroupAndAnAppInTwoZonesIsInBoth() {
        let memory = StackMemory(store: MemoryDocumentStore())
        _ = memory.remember(zoneID: first, bundleID: "a", title: "A")
        _ = memory.remember(zoneID: second, bundleID: "b", title: "B")
        _ = memory.remember(zoneID: second, bundleID: "a", title: "A")
        let grouping = FakeDockZoneGrouping()
        let service = DockZoneGroupsService(memory: memory, zones: { [first, second] in [("L", first, "1"), ("R", second, "-1")] }, grouping: grouping, displays: { [] }, restartDock: {})

        service.zonesDidChange()

        XCTAssertEqual(grouping.told.last, [.init(display: "L", zone: 1, label: "1", bundleID: "a", isCopy: false), .init(display: "R", zone: 2, label: "-1", bundleID: "b", isCopy: false),
                                            .init(display: "R", zone: 2, label: "-1", bundleID: "a", isCopy: false)])
    }

    func testOnlyTheZonesInUseHaveGroupsAlsoWhenEmpty() {
        let memory = StackMemory(store: MemoryDocumentStore())
        _ = memory.remember(zoneID: second, bundleID: "b", title: "B")
        let grouping = FakeDockZoneGrouping()
        let service = DockZoneGroupsService(memory: memory, zones: { [first] in [("L", first, "1")] }, grouping: grouping, displays: { [] }, restartDock: {})

        service.zonesDidChange()

        XCTAssertEqual(grouping.told.last, [.init(display: "L", zone: 1, label: "1", bundleID: DockZoneGroups.emptyZone, isCopy: false)], "the zone in use keeps its number")
    }

    func testTheButtonOfAZonesClosedAppsHidesThemAndShowsThemAgain() {
        let grouping = FakeDockZoneGrouping()
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first, second] in [("L", first, "1"), ("R", second, "1")] }, grouping: grouping,
                                            displays: { [] }, restartDock: {})

        grouping.onOpen?(DockZoneGroups.closedApps + 2)
        XCTAssertEqual(grouping.told.last?.map(\.hidesClosed), [false, true])
        grouping.onOpen?(DockZoneGroups.closedApps + 3)
        grouping.onOpen?(DockZoneGroups.closedApps + 2)
        XCTAssertEqual(grouping.told.last?.map(\.hidesClosed), [false, false])
        withExtendedLifetime(service) {}
    }

    func testZonesThatStartHidingTheirClosedAppsShowThemAfterAClick() {
        let grouping = FakeDockZoneGrouping()
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first, second] in [("L", first, "1"), ("R", second, "1")] }, grouping: grouping,
                                            displays: { [] }, restartDock: {}, startsHidingClosed: true)

        service.zonesDidChange()
        XCTAssertEqual(grouping.told.last?.map(\.hidesClosed), [true, true])
        grouping.onOpen?(DockZoneGroups.closedApps + 2)
        XCTAssertEqual(grouping.told.last?.map(\.hidesClosed), [true, false])
    }

    func testADropNamesTheZonesByTheirPlaceAndComesFromItsOwnDisplay() {
        let third = UUID()
        let grouping = FakeDockZoneGrouping()
        var placed: [[UUID]] = []
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first, second] in [("L", first, "1"), ("R", second, "1"), ("R", third, "2")] },
                                            grouping: grouping, displays: { [] }, restartDock: {}, place: { _, from, to, zones in placed.append([from, to] + zones) })

        grouping.onDrop?(DockZoneDrop(text: "R 2 3 a -")!)
        grouping.onDrop?(DockZoneDrop(text: "R 1 3 a -")!)
        grouping.onDrop?(DockZoneDrop(text: "R 2 1 a -")!)

        XCTAssertEqual(placed, [[second, third, second, third], [second, first, first, second, third]])
        withExtendedLifetime(service) {}
    }

    func testCrossDisplayDropMovesTheSourceAppAfterTheNamedTargetApp() {
        let memory = StackMemory(store: MemoryDocumentStore())
        _ = memory.remember(zoneID: first, bundleID: "moving", title: "Moving")
        _ = memory.remember(zoneID: second, bundleID: "first", title: "First")
        _ = memory.remember(zoneID: second, bundleID: "last", title: "Last")
        let grouping = FakeDockZoneGrouping()
        let service = DockZoneGroupsService(memory: memory, zones: { [("L", self.first, "1"), ("R", self.second, "1")] }, grouping: grouping,
                                            displays: { [] }, restartDock: {}, place: { drop, from, to, zones in
            memory.placeApp(drop.bundleID, inZone: from, toZone: to, after: drop.after, among: Set(zones))
        })

        grouping.onDrop?(DockZoneDrop(text: "L 1 2 moving first")!)

        XCTAssertTrue(memory.apps(inZones: [first]).isEmpty)
        XCTAssertEqual(memory.apps(inZones: [second]).map(\.bundleID), ["first", "moving", "last"])
        XCTAssertEqual(grouping.told.last?.filter { $0.zone == 2 }.map(\.bundleID), ["first", "moving", "last"])
        withExtendedLifetime(service) {}
    }

    func testADropFromAZoneIntoTheTilesWithoutAZoneRemovesTheAppFromThatZone() {
        let grouping = FakeDockZoneGrouping()
        var told: [String] = []
        let names: [UUID: String] = [first: "L", second: "R"]
        func name(_ zones: [UUID]) -> String { zones.compactMap { names[$0] }.joined() }
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first, second] in [("L", first, "1"), ("R", second, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {},
                                            remove: { told.append("remove \($0) \(names[$1] ?? "?") \(name($2))") })

        grouping.onDrop?(DockZoneDrop(text: "R 2 0 a -")!)
        // The zone is named on a display that is not the drop's: nothing.
        grouping.onDrop?(DockZoneDrop(text: "L 2 0 a -")!)

        XCTAssertEqual(told, ["remove a R LR"])
        withExtendedLifetime(service) {}
    }

    func testADropFromTheTilesWithoutAZoneOntoAZoneAddsTheAppToIt() {
        let grouping = FakeDockZoneGrouping()
        var told: [String] = []
        let names: [UUID: String] = [first: "L", second: "R"]
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first, second] in [("L", first, "1"), ("R", second, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {},
                                            add: { told.append("add \($0) \(names[$1] ?? "?")") })

        grouping.onDrop?(DockZoneDrop(text: "L 0 2 a -")!)
        grouping.onDrop?(DockZoneDrop(text: "L 0 9 a -")!)

        XCTAssertEqual(told, ["add a R"])
        withExtendedLifetime(service) {}
    }

    func testADropFromTheTilesWithoutAZoneAddsTheAppAndPutsItInTheShownGap() {
        let grouping = FakeDockZoneGrouping()
        var told: [String] = []
        let names: [UUID: String] = [first: "L", second: "R"]
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first, second] in [("L", first, "1"), ("R", second, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {},
                                            place: { drop, from, to, _ in told.append("place \(drop.bundleID) \(names[from] ?? "?") \(names[to] ?? "?") after \(drop.after ?? "-")") },
                                            add: { told.append("add \($0) \(names[$1] ?? "?")") })

        grouping.onDrop?(DockZoneDrop(text: "L 0 2 a b")!)
        grouping.onDrop?(DockZoneDrop(text: "L 0 2 a -")!)

        XCTAssertEqual(told, ["add a R", "place a R R after b", "add a R", "place a R R after -"])
        withExtendedLifetime(service) {}
    }

    func testADropBetweenTheTilesWithoutAZoneDoesNothing() {
        let grouping = FakeDockZoneGrouping()
        var told: [String] = []
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first] in [("L", first, "1")] }, grouping: grouping,
                                            displays: { [] }, restartDock: {},
                                            place: { _, _, _, _ in told.append("place") }, add: { _, _ in told.append("add") }, remove: { _, _, _ in told.append("remove") })

        grouping.onDrop?(DockZoneDrop(text: "L 0 0 a -")!)

        XCTAssertEqual(told, [])
        withExtendedLifetime(service) {}
    }

    func testAZoneMenuItemAddsRemovesOrSendsTheAppByItsPlace() {
        let grouping = FakeDockZoneGrouping()
        var told: [String] = []
        let names: [UUID: String] = [first: "L", second: "R"]
        func name(_ zones: [UUID]) -> String { zones.compactMap { names[$0] }.joined() }
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first, second] in [("L", first, "1"), ("R", second, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {},
                                            add: { told.append("add \($0) \(names[$1] ?? "?")") },
                                            remove: { told.append("remove \($0) \(names[$1] ?? "?") \(name($2))") },
                                            send: { told.append("send \($0) \(names[$1] ?? "?") \(names[$2] ?? "?") \(name($3))") })

        grouping.onZoneAction?(DockZoneAction(kind: .add, bundleID: "a", zone: 2))
        grouping.onZoneAction?(DockZoneAction(kind: .remove, bundleID: "a", zone: 1))
        grouping.onZoneAction?(DockZoneAction(kind: .send, bundleID: "a", zone: 1, target: 2))
        // A zone that is not there any more does nothing.
        grouping.onZoneAction?(DockZoneAction(kind: .send, bundleID: "a", zone: 1, target: 9))

        XCTAssertEqual(told, ["add a R", "remove a L LR", "send a L R LR"])
        withExtendedLifetime(service) {}
    }

    func testAClickedNumberOpensItsZoneAndAPlaceWithoutAZoneOpensNone() {
        let grouping = FakeDockZoneGrouping()
        var opened: [UUID] = []
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first, second] in [("L", first, "1"), ("R", second, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {}, open: { opened.append($0) })

        for place in [2, 0, 3, 1] { grouping.onOpen?(place) }

        XCTAssertEqual(opened, [second, first])
        withExtendedLifetime(service) {}
    }

    func testAClickOnTheLineAfterTheGroupsOpensAllZones() {
        let grouping = FakeDockZoneGrouping()
        var opened: [UUID] = [], all = 0
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first] in [("L", first, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {}, open: { opened.append($0) }, openAll: { all += 1 })

        grouping.onOpen?(-1)

        XCTAssertEqual(all, 1)
        XCTAssertEqual(opened, [])
        withExtendedLifetime(service) {}
    }

    func testThePaneFlipButtonAtTheLeftEndOfABarOpensSettingsAndNothingElse() {
        let grouping = FakeDockZoneGrouping()
        var opened: [UUID] = [], settings = 0
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first] in [("L", first, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {}, open: { opened.append($0) },
                                            openSettings: { settings += 1 })

        grouping.onOpen?(DockZoneGroups.settings)
        grouping.onOpen?(DockZoneGroups.settings)

        XCTAssertEqual(settings, 2)
        XCTAssertEqual(opened, [])
        withExtendedLifetime(service) {}
    }

    func testThePaneFlipButtonsMenuItemsDoTheirOwnThingAndNothingElse() {
        let grouping = FakeDockZoneGrouping()
        var opened: [UUID] = [], settings = 0, edit = 0, quit = 0, scene: [Int] = [], tools: [Int] = []
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first] in [("L", first, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {}, open: { opened.append($0) },
                                            openSettings: { settings += 1 }, editLayout: { edit += 1 }, quit: { quit += 1 },
                                            selectScene: { scene.append($0) }, pressEditorTool: { tools.append($0) })

        for code in [DockZoneGroups.settings, DockZoneGroups.editLayout, DockZoneGroups.quit, DockZoneGroups.scene - 2, DockZoneGroups.editorTool - 3] { grouping.onOpen?(code) }

        XCTAssertEqual(settings, 1)
        XCTAssertEqual(edit, 1)
        XCTAssertEqual(quit, 1)
        XCTAssertEqual(scene, [2])
        XCTAssertEqual(tools, [3])
        XCTAssertEqual(opened, [])
        withExtendedLifetime(service) {}
    }

    func testThePaneFlipButtonsMenuItemsAreWrittenWithTheGroups() {
        let grouping = FakeDockZoneGrouping()
        let items = [DockMenuItem(title: "Settings", code: DockZoneGroups.settings)]
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [] }, grouping: grouping,
                                            displays: { [] }, restartDock: {}, menuItems: { items })

        service.zonesDidChange()

        XCTAssertEqual(grouping.menus.last, items)
    }

    func testTheSettingsWindowIsToldToTheDock() {
        let grouping = FakeDockZoneGrouping()
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [] }, grouping: grouping, displays: { [] }, restartDock: {})

        service.settings(open: true)
        service.settings(open: false)

        XCTAssertEqual(grouping.settingsTold, [true, false])
    }

    func testTheZonesLightsSayWhichAreInViewAndWhichHasTheFocus() {
        let grouping = FakeDockZoneGrouping()
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first, second] in [("L", first, "1"), ("R", second, "2")] },
                                            grouping: grouping, displays: { [] }, restartDock: {},
                                            focusedZone: { [second = self.second] in second },
                                            zoneSpans: { [first = self.first] _, _ in [first: 0...1] },
                                            accent: { (dark: (1, 0, 0), light: (0, 1, 0)) })

        service.zonesDidChange()

        XCTAssertEqual(grouping.lightsTold.last?.text, "accent 1.0 0.0 0.0 0.0 1.0 0.0\nmove 0.15\n1 1 0 0.0 1.0 -1\n2 0 1 0.0 0.0 -2\n")
        withExtendedLifetime(service) {}
    }

    func testAFocusChangeLightsTheDockWithoutRearrangingIt() {
        let grouping = FakeDockZoneGrouping()
        var focused: UUID? = nil
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first] in [("L", first, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {},
                                            focusedZone: { focused }, zoneSpans: { [first = self.first] _, _ in [first: 0...1] },
                                            accent: { (dark: (1, 0, 0), light: (0, 1, 0)) })
        service.zonesDidChange()
        let arranged = grouping.told.count
        focused = first

        service.lightsDidChange()

        XCTAssertEqual(grouping.told.count, arranged)
        XCTAssertEqual(grouping.lightsTold.last?.text, "accent 1.0 0.0 0.0 0.0 1.0 0.0\nmove 0.15\n1 1 1 0.0 1.0 -1\n")
        withExtendedLifetime(service) {}
    }

    func testTheFocusedZoneBandCanBeTurnedOffAndTheZonesInViewKeepTheirs() {
        let grouping = FakeDockZoneGrouping()
        var focusedShown = false
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first] in [("L", first, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {},
                                            focusedZone: { [first = self.first] in first },
                                            zoneSpans: { [first = self.first] _, _ in [first: 0...1] },
                                            accent: { (dark: (1, 0, 0), light: (0, 1, 0)) },
                                            focusedLights: { focusedShown })

        service.zonesDidChange()
        XCTAssertEqual(grouping.lightsTold.last?.text, "accent 1.0 0.0 0.0 0.0 1.0 0.0\nmove 0.15\n1 1 0 0.0 1.0 -1\n")

        focusedShown = true
        service.lightsDidChange()

        XCTAssertEqual(grouping.lightsTold.last?.text, "accent 1.0 0.0 0.0 0.0 1.0 0.0\nmove 0.15\n1 1 1 0.0 1.0 -1\n")
        withExtendedLifetime(service) {}
    }

    func testFollowingAScrollLightsTheDockEveryFrameAndAGlideKeepsItsTime() {
        let grouping = FakeDockZoneGrouping()
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first] in [("L", first, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {},
                                            zoneSpans: { [first = self.first] display, offset in display == "L" ? [first: (offset ?? 0) > 0 ? 0.25...1 : 0...1] : [:] },
                                            accent: { (dark: (1, 0, 0), light: (0, 1, 0)) })

        service.followScroll(display: "L", offset: 0)
        service.followScroll(display: "L", offset: 10, glide: true)
        // A look while the layout has not yet come to stand where the last step put it keeps that step's spans.
        service.lightsDidChange()

        XCTAssertEqual(grouping.lightsTold.map { $0.text }, ["accent 1.0 0.0 0.0 0.0 1.0 0.0\nmove 0.06\n1 1 0 0.0 1.0 -1\n",
                                                             "accent 1.0 0.0 0.0 0.0 1.0 0.0\nmove 0.3\n1 1 0 0.25 1.0 -1\n",
                                                             "accent 1.0 0.0 0.0 0.0 1.0 0.0\nmove 0.15\n1 1 0 0.25 1.0 -1\n"])
        XCTAssertEqual(grouping.told.count, 0)
        withExtendedLifetime(service) {}
    }

    func testZonesOneAboveTheOtherAreToldAsOneColumnPerDisplay() {
        let grouping = FakeDockZoneGrouping()
        let third = UUID()
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()),
                                            zones: { [first, second, third] in [("L", first, "1"), ("L", second, "2"), ("R", third, "3")] },
                                            grouping: grouping, displays: { [] }, restartDock: {},
                                            zoneColumns: { [first = self.first, second = self.second] display in display == "L" ? [first: 0, second: 0] : [:] },
                                            accent: { (dark: (1, 0, 0), light: (0, 1, 0)) })

        service.zonesDidChange()

        XCTAssertEqual(grouping.lightsTold.last?.text, "accent 1.0 0.0 0.0 0.0 1.0 0.0\nmove 0.15\n1 0 0 0.0 0.0 0\n2 0 0 0.0 0.0 0\n3 0 0 0.0 0.0 -3\n")
        withExtendedLifetime(service) {}
    }

    func testADisplayWithAnotherResolutionArrangesTheDockAnew() {
        let grouping = FakeDockZoneGrouping()
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [] }, grouping: grouping, displays: { [] }, restartDock: {})
        service.start()
        let before = grouping.rearranged

        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let limit = Date(timeIntervalSinceNow: 2)
        while grouping.rearranged == before, Date() < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }

        XCTAssertEqual(grouping.rearranged, before + 1)
        withExtendedLifetime(service) {}
    }

    func testOtherDisplaysRestartTheDockOnceTheyHaveStayed() {
        var connected: Set<String> = ["L"], restarts = 0
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [] }, grouping: FakeDockZoneGrouping(),
                                            displays: { connected }, restartDock: { restarts += 1 })
        service.checkDisplays()
        connected = ["L", "R"]
        service.checkDisplays()
        service.checkDisplays()
        connected = ["L"]
        service.checkDisplays()
        connected = ["L", "R"]
        service.checkDisplays()
        service.checkDisplays()
        XCTAssertEqual(restarts, 0)
        service.checkDisplays()
        service.checkDisplays()
        XCTAssertEqual(restarts, 1)
    }
}
