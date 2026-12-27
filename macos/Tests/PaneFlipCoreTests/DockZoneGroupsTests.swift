import Testing
@testable import PaneFlipCore

struct DockZoneGroupsTests {
    private func entries(_ zones: [[String]]) -> [DockZoneEntry] {
        DockZoneGroups.entries(zones: zones.enumerated().map { ("L", "\($0.offset + 1)", $0.element) })
    }

    @Test func zonesAreGroupsInOrderWithTheirOwnNumbers() {
        #expect(entries([["a", "b"], ["c"]]) == [.init(display: "L", zone: 1, label: "1", bundleID: "a", isCopy: false), .init(display: "L", zone: 1, label: "1", bundleID: "b", isCopy: false),
                                                 .init(display: "L", zone: 2, label: "2", bundleID: "c", isCopy: false)])
    }

    @Test func anEmptyZoneIsThereWithoutAnApp() {
        let result = entries([["a"], [], ["b"]])
        #expect(result.map(\.zone) == [1, 2, 3])
        #expect(result.map(\.bundleID) == ["a", DockZoneGroups.emptyZone, "b"])
    }

    @Test func emptyZonesAloneKeepTheirNumbers() {
        #expect(entries([[], []]).map(\.zone) == [1, 2])
        #expect(entries([[], []]).map(\.bundleID) == [DockZoneGroups.emptyZone, DockZoneGroups.emptyZone])
    }

    @Test func anAppInSeveralZonesOfADisplayIsInEachAndOnlyTheFirstIsItsOwnTile() {
        let result = entries([["a"], ["b", "a"], ["a"]])
        #expect(result.map(\.bundleID) == ["a", "b", "a", "a"])
        #expect(result.map(\.isCopy) == [false, false, true, true])
    }

    @Test func eachDisplaysFirstIconOfAnAppIsItsOwnTile() {
        #expect(DockZoneGroups.entries(zones: [("L", "1", ["a"]), ("R", "1", ["a"]), ("R", "2", ["a"])]).map(\.isCopy) == [false, false, true])
    }

    @Test func anAppTwiceInOneZoneIsOneIconAndAnEmptyNameIsNone() {
        #expect(entries([["a", "a", ""]]).count == 1)
    }

    @Test func textHasOneLinePerIcon() {
        #expect(DockZoneGroups.text(entries([["a"], ["a"]])) == "L 1 0 0 1 a\nL 2 1 0 2 a\n")
        #expect(DockZoneGroups.text(DockZoneGroups.entries(zones: [("L", "1", ["a"]), ("L", "2", ["b"])], hiding: [2])) == "L 1 0 0 1 a\nL 2 0 1 2 b\n")
        #expect(DockZoneGroups.text([]) == "")
    }
}
