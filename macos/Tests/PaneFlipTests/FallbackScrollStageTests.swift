import PaneFlipCore
import XCTest

final class FallbackScrollStageTests: XCTestCase {
    private let preferred = FakeScrollStage()
    private let fallback = FakeScrollStage()
    private var available = false
    private lazy var stage = FallbackScrollStage(preferred: preferred, fallback: fallback) { [unowned self] in available }
    private let screen: ScreenInfo = {
        let frame = CGRect(x: 0, y: 0, width: 1000, height: 600)
        return ScreenInfo(key: "A", name: "Screen", size: frame.size, cocoaFrame: frame, cocoaVisibleFrame: frame, axVisible: frame)
    }()

    private func begin() {
        stage.begin(windows: [], on: screen, side: Parking.Sides(left: false, right: true)) {}
    }

    func testEveryScrollAsksWhichStageCanBeUsed() {
        begin()
        available = true
        begin()
        stage.follow(shift: 10)

        XCTAssertEqual(fallback.begun.count, 1)
        XCTAssertEqual(preferred.begun.count, 1)
        XCTAssertEqual(preferred.shifts, [10])
        XCTAssertEqual(fallback.shifts, [])
    }

    func testAStageThatIsLostDuringTheScrollHasPlacedNothing() {
        preferred.places = true
        available = true
        begin()
        XCTAssertTrue(stage.land())

        available = false
        XCTAssertFalse(stage.land())
        stage.finish {}
        XCTAssertEqual(preferred.finished, 1, "the stage that began is the one that is let go")
    }
}
