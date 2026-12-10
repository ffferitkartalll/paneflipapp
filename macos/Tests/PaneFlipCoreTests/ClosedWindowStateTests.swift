import XCTest
@testable import PaneFlipCore

final class ClosedWindowStateTests: XCTestCase {
    // The tags as the window server gave them for one window in each state.
    func testOnlyAClosedWindowCountsAsClosed() {
        XCTAssertTrue(ClosedWindowState.isClosed(orderedIn: false, tags: 0x0300_0001_0048_0001))
        XCTAssertFalse(ClosedWindowState.isClosed(orderedIn: false, tags: 0x1300_0001_0048_2001), "minimized")
        XCTAssertFalse(ClosedWindowState.isClosed(orderedIn: false, tags: 0x0300_0081_0048_0001), "its app is hidden")
        XCTAssertFalse(ClosedWindowState.isClosed(orderedIn: true, tags: 0x0300_0001_0048_2001), "on screen or on another desktop")
        XCTAssertFalse(ClosedWindowState.isClosed(orderedIn: false, tags: 0), "destroyed")
    }
}
