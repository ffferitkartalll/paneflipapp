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

    func testOnceStillRunsAtOnceWhenNothingMoves() {
        var ran = false
        scroll.onceStill { _ in ran = true }
        XCTAssertTrue(ran)
    }

    func testOnceStillRunsBeforeTheArrivalAndItsLetGoDropsAtTheArrival() {
        var endedAtRun: [String]?, letGoAtRun: (() -> Void)?
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        scroll.onceStill { letGo in
            endedAtRun = self.slider.ended
            letGoAtRun = letGo
        }
        run(0.2)
        XCTAssertNil(endedAtRun, "not before the last 80 ms")
        run(0.03)
        XCTAssertEqual(endedAtRun, ["land"], "asked for while the cards still move, out of sight")
        XCTAssertEqual(slider.ended, ["land"])
        letGoAtRun?()
        XCTAssertEqual(slider.ended, ["land"], "before the arrival: no drop yet")
        run(0.1)
        XCTAssertEqual(slider.ended, ["land", "drop"], "the arrival drops at once")
    }

    func testWithNothingWaitingTheCardsAreDroppedAtArrival() {
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        run(0.4)
        XCTAssertEqual(slider.ended, ["land", "drop"])
    }

    func testWithoutLetGoTheCardsAreDroppedOnceAfterTheHold() {
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        scroll.onceStill { _ in }
        run(0.3)
        XCTAssertEqual(slider.ended, ["land"])
        run(0.15)
        XCTAssertEqual(slider.ended, ["land"], "held")
        run(0.1)
        XCTAssertEqual(slider.ended, ["land", "drop"], "let go anyway")
        run(1)
        XCTAssertEqual(slider.ended, ["land", "drop"], "once")
    }

    func testLetGoAfterTheArrivalDropsThen() {
        var letGoAtRun: (() -> Void)?
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        scroll.onceStill { letGoAtRun = $0 }
        run(0.3)
        XCTAssertEqual(slider.ended, ["land"], "held at the arrival")
        letGoAtRun?()
        XCTAssertEqual(slider.ended, ["land", "drop"])
    }

    func testANewGlideInTheLastMomentsKeepsTheOldLetGoFromDropping() {
        var letGo: (() -> Void)?
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        scroll.onceStill { letGo = $0 }
        run(0.25)   // asked for, still gliding
        scroll.glide(on: screen, windows: [1], from: 300, to: 600) {}
        letGo?()
        XCTAssertEqual(slider.ended, ["land", "land"], "no drop: the new glide took over")
        run(0.3)
        XCTAssertEqual(slider.ended, ["land", "land", "drop"])
    }

    func testOnceStillInTheLastMomentsRunsAtOnceAndHoldsTheDrop() {
        var ran = false, letGo: (() -> Void)?
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        run(0.25)   // asked for already
        scroll.onceStill { ran = true; letGo = $0 }
        XCTAssertTrue(ran)
        run(0.1)   // the arrival
        XCTAssertEqual(slider.ended, ["land"], "held for its letGo")
        letGo?()
        XCTAssertEqual(slider.ended, ["land", "drop"])
    }

    func testALateTickAsksBeforeTheArrivalSoLetGoDropsAtOnce() {
        var runs = 0, letGo: (() -> Void)?
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        scroll.onceStill { runs += 1; letGo = $0 }
        clock += 0.35   // the main thread was busy: the next tick is at the arrival
        XCTAssertEqual(frame?(), true, "arrived, held for the frame")
        XCTAssertEqual(runs, 1)
        letGo?()
        XCTAssertEqual(slider.ended, ["land", "drop"], "at once, not after the hold")
    }

    func testOnceStillWaitsForTheLastGlideOfTheDisplay() {
        var runs = 0
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        scroll.onceStill { _ in runs += 1 }
        run(0.1)
        scroll.glide(on: screen, windows: [1], from: 300, to: 600) {}
        run(0.15)
        XCTAssertEqual(runs, 0, "the glide went on: still waiting")
        run(0.2)
        XCTAssertEqual(runs, 1)
    }

    func testANewGlideWhileRestingKeepsTheCardsAndTheOldLetGoDoesNothing() {
        var oldLetGo: (() -> Void)?
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        scroll.onceStill { oldLetGo = $0 }   // not let go: resting
        run(0.3)
        XCTAssertEqual(slider.ended, ["land"])

        scroll.glide(on: screen, windows: [1], from: 300, to: 600) {}
        oldLetGo?()
        XCTAssertEqual(slider.ended, ["land", "land"], "no drop: the new glide took over")

        run(0.3)
        XCTAssertEqual(slider.ended, ["land", "land", "drop"], "dropped at the new arrival, nothing waits")
    }

    func testOnceStillWhileRestingRunsAtOnceWithThisRestsLetGo() {
        var ran = false
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        scroll.onceStill { _ in }   // not let go: resting
        run(0.3)
        scroll.onceStill { letGo in
            ran = true
            letGo()
        }
        XCTAssertTrue(ran)
        XCTAssertEqual(slider.ended, ["land", "drop"])
    }

    func testCancelWhileRestingDropsOnceAndALateLetGoDoesNothing() {
        var lateLetGo: (() -> Void)?
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        scroll.onceStill { lateLetGo = $0 }   // not let go: resting
        run(0.3)
        scroll.cancel()
        XCTAssertEqual(slider.ended, ["land", "drop"])
        lateLetGo?()
        XCTAssertEqual(slider.ended, ["land", "drop"])
    }

    func testAnotherDisplaysGlideKeepsWhatWaits() {
        let other = ScreenInfo(key: "o", name: "O", size: CGSize(width: 1000, height: 500), cocoaFrame: CGRect(x: 1000, y: 0, width: 1000, height: 500),
                               cocoaVisibleFrame: CGRect(x: 1000, y: 0, width: 1000, height: 500), axVisible: CGRect(x: 1000, y: 0, width: 1000, height: 500))
        var runs = 0
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        scroll.onceStill { _ in runs += 1 }
        run(0.1)
        scroll.glide(on: other, windows: [2], from: 0, to: 300) {}
        run(0.15)
        XCTAssertEqual(runs, 0, "the display changed: what waited is kept")
        run(0.2)
        XCTAssertEqual(runs, 1)
    }

    func testCancelForgetsWhatWaits() {
        var runs = 0
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        scroll.onceStill { _ in runs += 1 }
        run(0.1)
        scroll.cancel()
        run(0.4)
        XCTAssertEqual(runs, 0)
        scroll.glide(on: screen, windows: [1], from: 0, to: 300) {}
        run(0.4)
        XCTAssertEqual(runs, 0, "forgotten for good")
    }
}
