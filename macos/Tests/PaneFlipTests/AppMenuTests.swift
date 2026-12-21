import XCTest
import PaneFlipCore

final class AppMenuTests: XCTestCase {
    func testTheDockMenuIsTheScenesThenEditLayoutThenQuitWithLinesBetweenAndNoSettings() {
        let first = DisplayScene(name: "First"), second = DisplayScene(name: "Second")

        let items = AppMenu.dockItems(scenes: [first, second], active: second.id)

        XCTAssertEqual(items.map(\.title), ["Scene", "", "Edit layout", "", "Quit"])
        XCTAssertEqual(items.map(\.isSeparator), [false, true, false, true, false])
        XCTAssertEqual(items[0].submenu.map(\.code), [DockZoneGroups.scene, DockZoneGroups.scene - 1])
        XCTAssertEqual(items[0].submenu.map(\.isMarked), [false, true])
        XCTAssertFalse(items.contains { $0.code == DockZoneGroups.settings })
    }
}
