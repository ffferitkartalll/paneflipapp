import XCTest
@testable import PaneFlipCore

final class ParkingTests: XCTestCase {
    private let display = CGRect(x: 0, y: 0, width: 5120, height: 1440)

    func testWithNoDisplayBesideItWindowsParkOnBothSides() {
        let above = CGRect(x: 1713, y: -1050, width: 1680, height: 1050)   // touches only the top edge
        XCTAssertEqual(Parking.sides(of: display, others: []), Parking.Sides(left: true, right: true))
        XCTAssertEqual(Parking.sides(of: display, others: [above]), Parking.Sides(left: true, right: true))
    }

    func testADisplayOnTheRightLeavesOnlyTheLeft() {
        let right = CGRect(x: 5120, y: 200, width: 1920, height: 1080)
        XCTAssertEqual(Parking.sides(of: display, others: [right]), Parking.Sides(left: true, right: false))
    }

    func testDisplaysOnBothSidesMeanNoParking() {
        let right = CGRect(x: 5120, y: 0, width: 1920, height: 1080)
        let left = CGRect(x: -1920, y: 300, width: 1920, height: 1080)
        XCTAssertTrue(Parking.sides(of: display, others: [left, right]).isEmpty)
    }

    func testAZoneWaitsOnTheSideItLiesTowardOrElseOnTheOtherFreeOne() {
        let left = CGRect(x: -900, y: 0, width: 800, height: 100), right = CGRect(x: 6000, y: 0, width: 800, height: 100)
        let both = Parking.Sides(left: true, right: true)
        XCTAssertEqual(Parking.side(of: left, on: display, sides: both), .left)
        XCTAssertEqual(Parking.side(of: right, on: display, sides: both), .right)
        XCTAssertEqual(Parking.side(of: left, on: display, sides: Parking.Sides(left: false, right: true)), .right)
        XCTAssertNil(Parking.side(of: left, on: display, sides: Parking.Sides(left: false, right: false)))
    }

    func testAParkedWindowKeepsOnePixelOnTheDisplay() {
        let zone = CGRect(x: 6000, y: 66, width: 1280, height: 1344)
        XCTAssertEqual(Parking.frame(for: zone, on: display, side: .right), CGRect(x: 5119, y: 66, width: 1280, height: 1344))
        XCTAssertEqual(Parking.frame(for: zone, on: display, side: .left), CGRect(x: -1279, y: 66, width: 1280, height: 1344))
    }

    func testAWindowFollowsItsZoneUntilOnlyAPixelIsLeftOnTheDisplay() {
        let zone = CGRect(x: 300, y: 0, width: 400, height: 100)
        XCTAssertEqual(Parking.standing(zone, on: display).minX, 300)
        XCTAssertEqual(Parking.standing(zone.offsetBy(dx: 5000, dy: 0), on: display).minX, 5119)
        XCTAssertEqual(Parking.standing(zone.offsetBy(dx: -900, dy: 0), on: display).minX, -399)
        XCTAssertEqual(Parking.standing(zone, on: display).size, zone.size)
    }
}

extension ParkingTests {
    func testAWindowWithAWidthOfItsOwnKeepsOnePixelOnTheDisplay() {
        let left = CGRect(x: -399, y: 66, width: 400, height: 500), right = CGRect(x: 5119, y: 66, width: 400, height: 500)
        for width in [230, 400, 600] as [CGFloat] {
            XCTAssertEqual(Parking.origin(at: left, side: .left, width: width), CGPoint(x: 1 - width, y: 66))
            XCTAssertEqual(Parking.origin(at: right, side: .right, width: width), right.origin)
        }
    }

    func testAWindowStandsWhereItsZoneIsWhileAnyOfItIsInView() {
        let display = CGRect(x: 0, y: 0, width: 1000, height: 500), zone = CGRect(x: 1000, y: 0, width: 250, height: 500)
        let both = Parking.Sides(left: true, right: true)
        XCTAssertEqual(Parking.frame(for: zone, shiftedBy: -100, on: display, sides: both), CGRect(x: 900, y: 0, width: 250, height: 500))
        XCTAssertEqual(Parking.frame(for: zone, shiftedBy: -250, on: display, sides: both), CGRect(x: 750, y: 0, width: 250, height: 500))
    }

    func testAWindowOutOfViewWaitsAtTheSideItLeftByOrElseTheFreeOne() {
        let display = CGRect(x: 0, y: 0, width: 1000, height: 500), zone = CGRect(x: 1000, y: 0, width: 250, height: 500)
        let both = Parking.Sides(left: true, right: true)
        XCTAssertEqual(Parking.frame(for: zone, shiftedBy: 0, on: display, sides: both), CGRect(x: 999, y: 0, width: 250, height: 500))
        XCTAssertEqual(Parking.frame(for: zone, shiftedBy: -1500, on: display, sides: both), CGRect(x: -249, y: 0, width: 250, height: 500), "out at the left")
        XCTAssertEqual(Parking.frame(for: zone, shiftedBy: 0, on: display, sides: Parking.Sides(left: true, right: false)), CGRect(x: -249, y: 0, width: 250, height: 500))
    }
}
