import XCTest
@testable import PaneFlipCore

final class ClosedWindowStateTests: XCTestCase {
    func testOnlyAClosedWindowCountsAsClosed() {
        XCTAssertTrue(ClosedWindowState.isClosed(orderedIn: false, appHidden: false, minimized: false))
        XCTAssertFalse(ClosedWindowState.isClosed(orderedIn: false, appHidden: false, minimized: true), "minimized")
        XCTAssertFalse(ClosedWindowState.isClosed(orderedIn: false, appHidden: true, minimized: false), "its app is hidden")
        XCTAssertFalse(ClosedWindowState.isClosed(orderedIn: true, appHidden: false, minimized: false), "on screen or on another desktop")
    }

    func testAToolbarsStripIsNoWindow() {
        XCTAssertTrue(ClosedWindowState.isWindow(height: 600))
        XCTAssertFalse(ClosedWindowState.isWindow(height: 30))
    }
}
