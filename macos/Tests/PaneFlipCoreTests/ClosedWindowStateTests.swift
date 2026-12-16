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

    func testWhatGivesAnAppItsDot() {
        XCTAssertTrue(ClosedWindowState.isOpen(orderedIn: true, tags: 0x0300_0001_0048_2001, height: 600), "on screen or on another desktop")
        XCTAssertTrue(ClosedWindowState.isOpen(orderedIn: false, tags: 0x1300_0001_0048_2001, height: 600), "minimized")
        XCTAssertFalse(ClosedWindowState.isOpen(orderedIn: false, tags: 0x0300_0001_0048_0001, height: 600), "closed")
        XCTAssertFalse(ClosedWindowState.isOpen(orderedIn: false, tags: 0, height: 600), "destroyed")
        XCTAssertFalse(ClosedWindowState.isOpen(orderedIn: true, tags: 0x2000_0009_0040, height: 30), "a toolbar's strip")
    }
}
