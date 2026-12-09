import XCTest

final class WindowHomeTests: XCTestCase {
    func testOnlyTheLastWholeListCounts() {
        let old = WindowHome(pid: 1, window: 2, frame: CGRect(x: 0, y: 25, width: 400, height: 300))
        let new = WindowHome(pid: 3, window: 4, frame: CGRect(x: -800.5, y: 25, width: 800, height: 600))
        XCTAssertEqual(WindowHome.lastList(in: "\(old.line)\nend\n\(new.line)\nend\n\(old.line)\n"), [new])
        XCTAssertEqual(WindowHome.lastList(in: "\(old.line)\nend\nend\n"), [], "no window held any more")
        XCTAssertEqual(WindowHome.lastList(in: "\(old.line)\n"), [])
    }
}
