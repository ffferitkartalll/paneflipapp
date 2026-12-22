import Foundation
import Testing
@testable import PaneFlipCore

struct DockZonePlacementTests {
    private let one = UUID(), two = UUID()
    private func memory() -> StackMemory {
        let memory = StackMemory(store: MemoryStore())
        for app in ["a", "b", "c"] { _ = memory.remember(zoneID: one, bundleID: app, title: app) }
        _ = memory.remember(zoneID: two, bundleID: "d", title: "d")
        return memory
    }
    private func apps(_ memory: StackMemory, _ zone: UUID) -> [String] { memory.apps(inZones: [one, two]).filter { $0.zoneID == zone }.map(\.bundleID) }

    @Test(arguments: [("a", "c", ["b", "c", "a"]), ("c", nil, ["c", "a", "b"]), ("c", "a", ["a", "c", "b"]), ("b", "gone", ["a", "b", "c"])] as [(String, String?, [String])])
    func reordersInsideAZone(app: String, after: String?, expected: [String]) {
        let memory = memory()
        memory.placeApp(app, inZone: one, toZone: one, after: after, among: [one, two])
        #expect(apps(memory, one) == expected)
    }

    @Test(arguments: [(nil, ["d", "a", "b", "c"]), ("a", ["a", "d", "b", "c"]), ("c", ["a", "b", "c", "d"])] as [(String?, [String])])
    func anAppAddedToAZoneStandsInTheGapItWasDroppedIn(after: String?, expected: [String]) {
        let memory = memory()
        _ = memory.remember(zoneID: one, bundleID: "d", title: "d")
        memory.placeApp("d", inZone: one, toZone: one, after: after, among: [one, two])
        #expect(apps(memory, one) == expected)
    }

    @Test func movesToAnotherZoneAtTheDroppedPlace() {
        let memory = memory()
        memory.placeApp("b", inZone: one, toZone: two, after: nil, among: [one, two])
        #expect(apps(memory, one) == ["a", "c"])
        #expect(apps(memory, two) == ["b", "d"])
    }

    @Test func aZoneThatHasTheAppTakesNoSecond() {
        let memory = memory()
        _ = memory.remember(zoneID: two, bundleID: "a", title: "a")
        memory.placeApp("a", inZone: one, toZone: two, after: nil, among: [one, two])
        #expect(apps(memory, one) == ["a", "b", "c"])
        #expect(apps(memory, two) == ["d", "a"])
    }

    @Test func dropTextIsRead() {
        #expect(DockZoneDrop(text: "L 2 3 a -")?.after == nil)
        #expect(DockZoneDrop(text: "L 2 3 a b")?.after == "b")
        #expect(DockZoneDrop(text: "L x 3 a b") == nil)
        // 0 is the tiles without a zone, at either end of the drop.
        #expect(DockZoneDrop(text: "L 0 2 a -")?.from == 0)
        #expect(DockZoneDrop(text: "L 1 0 a -")?.to == 0)
    }
}
