import XCTest

@MainActor
final class AccentHeldTests: XCTestCase {
    func testTheAccentFramesComeBackOnlyOnceTheCardHasSettled() async throws {
        let model = ZoneWindowsModel()
        model.holdAccent()
        XCTAssertTrue(model.accentHeld)
        model.releaseAccent(after: 0.05)
        XCTAssertTrue(model.accentHeld)   // not yet
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(model.accentHeld)
    }

    func testACardTakenUpMeanwhileKeepsTheAccentFramesAway() async throws {
        let model = ZoneWindowsModel()
        model.holdAccent()
        model.releaseAccent(after: 0.05)
        model.holdAccent()   // taken up again before the first rest ran out
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(model.accentHeld)
    }

    func testThePointerRestsWhileACardSettlesAndNotLonger() async throws {
        let model = ZoneWindowsModel()
        model.hovered = "a"
        model.settle(for: 0.05)
        XCTAssertTrue(model.pointerRests)
        XCTAssertNil(model.hovered)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(model.pointerRests)
        XCTAssertFalse(model.accentHeld)
    }
}

@MainActor
final class TakeFocusTests: XCTestCase {
    private func zone(focus: String?) -> ZoneWindowsModel {
        let model = ZoneWindowsModel()
        model.highlighted = focus
        return model
    }

    func testTheFocusGoesWithItsCardToAnotherZone() {
        let a = zone(focus: "w1"), b = zone(focus: nil)
        b.takeFocus(of: "w1", from: a)
        XCTAssertEqual(b.highlighted, "w1")
        XCTAssertTrue(b.tracksFocus)
        XCTAssertFalse(a.tracksFocus)
    }

    func testACardWithoutTheFocusTakesNothing() {
        let a = zone(focus: "w1"), b = zone(focus: nil)
        b.takeFocus(of: "w2", from: a)
        XCTAssertNil(b.highlighted)
        XCTAssertTrue(a.tracksFocus)
    }

    func testCarriedThroughAZoneAndBackTheFocusIsWhereTheCardIs() {
        let a = zone(focus: "w1"), b = zone(focus: nil)
        b.takeFocus(of: "w1", from: a)
        a.takeFocus(of: "w1", from: b)
        XCTAssertTrue(a.tracksFocus)
        XCTAssertFalse(b.tracksFocus)
        XCTAssertEqual(a.highlighted, "w1")
    }
}
