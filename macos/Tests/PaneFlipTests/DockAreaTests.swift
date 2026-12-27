import XCTest
import CoreGraphics

final class DockAreaTests: XCTestCase {
    private let display = CGRect(x: 0, y: 0, width: 1680, height: 1050)
    private var area: CGRect { CGRect(x: 0, y: 30, width: 1680, height: 1020) }   // below the menu bar

    func testADockAtTheBottomTakesItsStrip() {
        let dock = CGRect(x: 200, y: 976, width: 1280, height: 60)
        let usable = DockArea.excluding(dock, from: area, orientation: nil, onDisplay: display)
        XCTAssertEqual(usable, CGRect(x: 0, y: 30, width: 1680, height: 946))
    }

    func testADockOnAnotherDisplayChangesNothing() {
        let dock = CGRect(x: 2000, y: 1370, width: 1228, height: 60)
        XCTAssertEqual(DockArea.excluding(dock, from: area, orientation: nil, onDisplay: display), area)
    }

    func testRoomTheSystemAlreadyMadeForTheDockIsNotTakenTwice() {
        let dock = CGRect(x: 200, y: 976, width: 1280, height: 60)
        let reserved = CGRect(x: 0, y: 30, width: 1680, height: 950)   // the system left 70 points at the bottom
        XCTAssertEqual(DockArea.excluding(dock, from: reserved, orientation: nil, onDisplay: display), reserved)
    }

    func testNoDockChangesNothing() {
        XCTAssertEqual(DockArea.excluding(nil, from: area, orientation: nil, onDisplay: display), area)
    }

    func testADockAtTheSideTakesItsStrip() {
        let left = CGRect(x: 0, y: 300, width: 70, height: 600)
        XCTAssertEqual(DockArea.excluding(left, from: area, orientation: "left", onDisplay: display),
                       CGRect(x: 70, y: 30, width: 1610, height: 1020))
        let right = CGRect(x: 1610, y: 300, width: 70, height: 600)
        XCTAssertEqual(DockArea.excluding(right, from: area, orientation: "right", onDisplay: display),
                       CGRect(x: 0, y: 30, width: 1610, height: 1020))
    }

    func testTheTrayIsWidenedToTheWholeStripOfItsEdge() {
        let tray = CGRect(x: 200, y: 980, width: 1280, height: 60)
        XCTAssertEqual(DockArea.reserved(tray, strip: 70, orientation: nil, onDisplay: display), CGRect(x: 200, y: 980, width: 1280, height: 70))
        XCTAssertEqual(DockArea.reserved(tray, strip: 60, orientation: "bottom", onDisplay: display), CGRect(x: 200, y: 990, width: 1280, height: 60))
        XCTAssertEqual(DockArea.reserved(CGRect(x: 5, y: 300, width: 60, height: 600), strip: 70, orientation: "left", onDisplay: display),
                       CGRect(x: 0, y: 300, width: 70, height: 600))
        XCTAssertEqual(DockArea.reserved(CGRect(x: 1620, y: 300, width: 60, height: 600), strip: 70, orientation: "right", onDisplay: display),
                       CGRect(x: 1610, y: 300, width: 70, height: 600))
    }

    func testADockThatMakesItsIconsSmallerForWantOfRoomLeavesTheZonesAsTheyAre() {
        let full = CGRect(x: 30, y: 986, width: 1620, height: 59), short = CGRect(x: 300, y: 986, width: 1080, height: 59)
        XCTAssertEqual(DockArea.strip(inset: 65, last: 66, dock: full, orientation: nil, onDisplay: display), 66)
        XCTAssertEqual(DockArea.strip(inset: 65, last: 66, dock: short, orientation: nil, onDisplay: display), 65)
        XCTAssertEqual(DockArea.strip(inset: 67, last: 66, dock: full, orientation: nil, onDisplay: display), 67)
        XCTAssertEqual(DockArea.strip(inset: 65, last: nil, dock: full, orientation: nil, onDisplay: display), 65)
        XCTAssertEqual(DockArea.strip(inset: 65, last: 66, dock: CGRect(x: 5, y: 40, width: 59, height: 1000), orientation: "left", onDisplay: display), 66)
        // One point counts for the whole strip, which the tray alone would not show.
        let strip = DockArea.reserved(full, strip: 66, orientation: nil, onDisplay: display)
        XCTAssertEqual(DockArea.excluding(strip, from: CGRect(x: 0, y: 30, width: 1680, height: 955), orientation: nil, onDisplay: display, slack: 0.5).height, 954)
    }

    /// A Dock with no room left comes near the two edges beside its own. It is no Dock of those: taken for one, it left the zones a strip a few points wide.
    func testADockAsLongAsItsEdgeTakesNothingFromTheEdgesBesideIt() {
        let above = CGRect(x: 0, y: 30, width: 1680, height: 954)   // the system keeps the strip free
        for width in stride(from: 1560, through: 1686, by: 2) as StrideThrough<CGFloat> {
            let tray = CGRect(x: (1680 - width) / 2, y: 980, width: width, height: 60)
            let strip = DockArea.reserved(tray, strip: 66, orientation: "bottom", onDisplay: display)
            XCTAssertEqual(DockArea.excluding(strip, from: above, orientation: "bottom", onDisplay: display, slack: 0.5), above, "\(width) wide")
            XCTAssertEqual(DockArea.excluding(tray, from: above, orientation: nil, onDisplay: display), above, "\(width) wide, before the strip is known")
        }
        let right = CGRect(x: 66, y: 30, width: 1614, height: 1020), left = CGRect(x: 0, y: 30, width: 1614, height: 1020)
        XCTAssertEqual(DockArea.excluding(CGRect(x: 0, y: 35, width: 66, height: 1010), from: right, orientation: "left", onDisplay: display), right)
        XCTAssertEqual(DockArea.excluding(CGRect(x: 1614, y: 35, width: 66, height: 1010), from: left, orientation: "right", onDisplay: display), left)
    }

    func testADockThatReachesAFewPointsOverTheDisplayBesideItTakesNothingThere() {
        let dock = CGRect(x: -3, y: 980, width: 1686, height: 60)
        for beside in [CGRect(x: 1680, y: 0, width: 1680, height: 1050), CGRect(x: -1680, y: 0, width: 1680, height: 1050)] {
            let area = CGRect(x: beside.minX, y: 30, width: 1680, height: 1020)
            XCTAssertEqual(DockArea.excluding(dock, from: area, orientation: nil, onDisplay: beside, slack: 0.5), area)
        }
    }

    func testAStandInForAMissedDockTakesTheStripOfItsEdge() {
        for orientation in [nil, "left", "right"] {
            let stand = DockArea.reserved(DockArea.standIn(orientation: orientation, onDisplay: display), strip: 70, orientation: orientation, onDisplay: display)
            let usable = DockArea.excluding(stand, from: area, orientation: orientation, onDisplay: display)
            switch orientation {
            case "left": XCTAssertEqual(usable, CGRect(x: 70, y: 30, width: 1610, height: 1020))
            case "right": XCTAssertEqual(usable, CGRect(x: 0, y: 30, width: 1610, height: 1020))
            default: XCTAssertEqual(usable, CGRect(x: 0, y: 30, width: 1680, height: 950))
            }
        }
    }
}
