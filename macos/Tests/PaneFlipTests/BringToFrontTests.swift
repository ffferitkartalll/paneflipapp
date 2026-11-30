import XCTest

@MainActor
final class BringToFrontTests: XCTestCase {
    func testTheEdgeGoesBackWithTheCardChosen() {
        let model = ZoneWindowsModel()
        model.front = "w1"
        model.carryEdgeOnFront()
        XCTAssertEqual(model.edgeCard, "w1")
        model.bringToFront("w2")
        XCTAssertEqual(model.edgeCard, "w2")
        XCTAssertEqual(model.front, "w2")
    }

    func testAZoneWithNoEdgeStaysWithNone() {
        let model = ZoneWindowsModel()
        model.front = "w1"
        model.bringToFront("w2")
        XCTAssertNil(model.edgeCard)
        XCTAssertEqual(model.front, "w2")
    }
}
