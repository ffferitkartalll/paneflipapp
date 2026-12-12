import XCTest
@testable import PaneFlipCore

final class NoticePlacementTests: XCTestCase {
    func testTheFootStandsTwiceTheMarginAboveTheFootOfTheAreaAndTheNoticeInItsMiddle() {
        // A Dock at the bottom: the area starts above it.
        let area = CGRect(x: 0, y: 80, width: 1000, height: 700)
        let frame = NoticePlacement.frame(size: CGSize(width: 300, height: 28), in: area, margin: 20)
        XCTAssertEqual(frame, CGRect(x: 350, y: 120, width: 300, height: 28))
    }

    func testADockAtTheSideMovesTheMiddleAndNotTheFoot() {
        let area = CGRect(x: 70, y: 0, width: 930, height: 780)
        let frame = NoticePlacement.frame(size: CGSize(width: 300, height: 28), in: area, margin: 8)
        XCTAssertEqual(frame.midX, area.midX)
        XCTAssertEqual(frame.minY, 16)
    }

    func testANoticeWiderThanTheAreaIsAsWideAsTheArea() {
        let area = CGRect(x: 0, y: 0, width: 400, height: 300)
        let frame = NoticePlacement.frame(size: CGSize(width: 900, height: 28), in: area, margin: 0)
        XCTAssertEqual(frame.width, 400)
        XCTAssertEqual(frame.minX, 0)
        XCTAssertEqual(frame.minY, 0)
    }

    func testBelowScreenKeepsTheSizeAndTheSideAndEndsAtTheScreensFoot() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let frame = CGRect(x: 350, y: 120, width: 300, height: 28)
        XCTAssertEqual(NoticePlacement.belowScreen(frame, of: screen), CGRect(x: 350, y: -28, width: 300, height: 28))
    }
}
