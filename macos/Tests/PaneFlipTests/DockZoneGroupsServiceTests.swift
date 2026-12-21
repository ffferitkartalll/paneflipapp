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

    func testAZoneThatIsNotInUseHasNoGroup() {
        let memory = StackMemory(store: MemoryDocumentStore())
        _ = memory.remember(zoneID: second, bundleID: "b", title: "B")
        let grouping = FakeDockZoneGrouping()
        let service = DockZoneGroupsService(memory: memory, zones: { [first] in [("L", first, "1")] }, grouping: grouping, displays: { [] }, restartDock: {})

        service.zonesDidChange()

        XCTAssertEqual(grouping.told.last, [])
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
        var opened: [UUID] = [], settings = 0, edit = 0, quit = 0, scene: [Int] = []
        let service = DockZoneGroupsService(memory: StackMemory(store: MemoryDocumentStore()), zones: { [first] in [("L", first, "1")] },
                                            grouping: grouping, displays: { [] }, restartDock: {}, open: { opened.append($0) },
                                            openSettings: { settings += 1 }, editLayout: { edit += 1 }, quit: { quit += 1 },
                                            selectScene: { scene.append($0) })

        for code in [DockZoneGroups.settings, DockZoneGroups.editLayout, DockZoneGroups.quit, DockZoneGroups.scene - 2] { grouping.onOpen?(code) }

        XCTAssertEqual(settings, 1)
        XCTAssertEqual(edit, 1)
        XCTAssertEqual(quit, 1)
        XCTAssertEqual(scene, [2])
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
