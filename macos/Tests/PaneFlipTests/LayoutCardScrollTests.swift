import XCTest

final class LayoutCardScrollTests: XCTestCase {
    private let cards = FakeZoneCards(), slider = FakeCardSlider()
    private var clock: TimeInterval = 0
    private var frame: (() -> Bool)?
    private lazy var scroll = LayoutCardScroll(cards: cards, slider: slider, metronome: { [unowned self] _, tick in frame = tick },
                                               now: { [unowned self] in clock })
    private let screen = ScreenInfo(key: "s", name: "S", size: CGSize(width: 1000, height: 500), cocoaFrame: CGRect(x: 0, y: 0, width: 1000, height: 500),
                                    cocoaVisibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 500), axVisible: CGRect(x: 0, y: 0, width: 1000, height: 500))

    private func run(_ seconds: TimeInterval) {
        for _ in 0 ..< Int(seconds * 100) {
            clock += 0.01
            if frame?() == false { frame = nil }
        }
    }

    func testTheCardsFollowTheFingersThenGoToARestAndLand() {
        cards.shown = [1: CGRect(x: 100, y: 50, width: 200, height: 100), 2: CGRect(x: 1100, y: 50, width: 200, height: 100)]
        scroll.beginScrub(on: screen, windows: [1, 2], offset: 0, range: 0 ... 1000)
        XCTAssertEqual(slider.taken.sorted(), [1, 2])
        scroll.scrub(by: -600, at: 0)
        run(1)
        XCTAssertEqual(slider.distance, -600, "with the fingers")
        var rested: CGFloat?
        scroll.endScrub(rests: [0, 1000]) { rested = $0 }
        XCTAssertEqual(rested, 1000, "told at the release, before the cards are there")
        XCTAssertEqual(slider.ended, ["land"])
        run(0.4)
        XCTAssertEqual(rested, 1000)
        XCTAssertEqual(slider.distance, -1000)
        XCTAssertEqual(slider.ended, ["land", "drop"])
        XCTAssertNil(frame)
    }

    func testASecondTurnOnTheWayGoesOnFromThereAndClosingLetsGo() {
        var arrivals = 0
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) { arrivals += 1 }
        run(0.1)
        scroll.glide(on: screen, windows: [1], from: 300, to: 600) { arrivals += 1 }
        run(0.1)
        XCTAssertLessThan(slider.distance, -100, "no step back")
        scroll.cancel()
        XCTAssertEqual(slider.ended, ["land", "land", "drop"])
        XCTAssertEqual(arrivals, 2)
    }

    func testTheDisplayThatMovesIsToldForFramesMadeOnTheWay() {
        scroll.beginScrub(on: screen, windows: [1], offset: 0, range: 0 ... 1000)
        XCTAssertEqual(slider.area, screen.axVisible)
    }

    func testTheScrollIsToldEveryFrameForTheDocksBands() {
        var told: [CGFloat] = []
        scroll.onShow = { told.append($1) }
        scroll.beginScrub(on: screen, windows: [1], offset: 0, range: 0 ... 1000)
        scroll.scrub(by: -600, at: 0)
        run(1)
        XCTAssertEqual(told.last, 600)
        scroll.cancel()
        XCTAssertEqual(told.last, 0, "back to where the system has them")
    }
}
