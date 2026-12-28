import XCTest

final class MissionControlShieldTests: XCTestCase {
    private let displays = [CGSize(width: 1680, height: 1050)]

    private func window(owner: String = "WindowManager", layer: Int = 19, width: CGFloat = 1680, height: CGFloat = 1050) -> [String: Any] {
        [kCGWindowOwnerName as String: owner, kCGWindowLayer as String: layer, kCGWindowBounds as String: ["Width": width, "Height": height, "X": 0, "Y": 0]]
    }

    func testTheWindowManagersWindowOverAWholeDisplayAtTheShieldLayerIsTheShield() {
        XCTAssertTrue(MissionControlShield.matches(window(), displays: displays, isDocks: false))
    }

    func testWhereTheDockDrawsMissionControlItsWindowIsTheShield() {
        XCTAssertTrue(MissionControlShield.matches(window(owner: "Dock", layer: 18), displays: displays, isDocks: true))
        XCTAssertFalse(MissionControlShield.matches(window(), displays: displays, isDocks: true))
        XCTAssertFalse(MissionControlShield.matches(window(owner: "Dock", layer: 18), displays: displays, isDocks: false))
    }

    func testAnotherOwnerLayerOrSizeIsNoShield() {
        XCTAssertFalse(MissionControlShield.matches(window(owner: "Finder"), displays: displays))
        XCTAssertFalse(MissionControlShield.matches(window(layer: 14), displays: displays), "the strip of desktops")
        XCTAssertFalse(MissionControlShield.matches(window(height: 96), displays: displays))
    }
}
