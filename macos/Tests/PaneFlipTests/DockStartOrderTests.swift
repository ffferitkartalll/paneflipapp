import XCTest

final class DockStartOrderTests: XCTestCase {
    func testADockThatBeganBeforeTheAppIsTheOneBeingReplaced() {
        // It is slid away and nothing is waited for in it.
        XCTAssertEqual(DockStartOrder(dock: 100, app: 200).dockBeganBeforeApp, true)
    }

    func testADockThatBeganAfterTheAppIsTheAppsOwn() {
        // Its preload is waited for.
        XCTAssertEqual(DockStartOrder(dock: 300, app: 200).dockBeganBeforeApp, false)
    }

    func testAnUnknownStartHasNoAnswer() {
        // The payload falls back to the Dock's age; the installer does not wait.
        XCTAssertNil(DockStartOrder(dock: nil, app: 200).dockBeganBeforeApp)
        XCTAssertNil(DockStartOrder(dock: 100, app: nil).dockBeganBeforeApp)
        XCTAssertNil(DockStartOrder(dock: 0, app: 200).dockBeganBeforeApp)
    }
}
