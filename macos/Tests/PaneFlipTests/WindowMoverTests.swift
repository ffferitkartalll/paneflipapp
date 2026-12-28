import CoreGraphics
import XCTest

final class WindowMoverTests: XCTestCase {
    func testAtTheLeftEdgeTheWindowsRightEdgeIsWhatGoesToItsPlace() {
        let windows = FakeWindowSystem()
        let mover = WindowMover(windows: windows, background: { $0() })
        for id: CGWindowID in [1, 2] { windows.setFrame(CGRect(x: 0, y: 0, width: 100, height: 80), of: .fake(id)) }

        mover.move(.fake(1), to: CGPoint(x: -399, y: 4), rightEdge: 1)
        mover.move(.fake(2), to: CGPoint(x: 999, y: 4))

        XCTAssertEqual(windows.frames[1]?.origin, CGPoint(x: -99, y: 4))
        XCTAssertEqual(windows.frames[2]?.origin, CGPoint(x: 999, y: 4))
    }
}
