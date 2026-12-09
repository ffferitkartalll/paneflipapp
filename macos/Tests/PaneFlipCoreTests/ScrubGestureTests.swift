import XCTest
@testable import PaneFlipCore

final class ScrubGestureTests: XCTestCase {
    private func swipe(_ steps: [(delta: CGFloat, at: TimeInterval)]) -> ScrubGesture {
        var gesture = ScrubGesture()
        for step in steps { gesture.add(step.delta, at: step.at) }
        return gesture
    }

    func testTheOffsetStaysInsideItsLimits() {
        let range: ClosedRange<CGFloat> = -800 ... 400

        var gesture = ScrubGesture()
        gesture.limit(to: range)
        gesture.add(500, at: 0)
        XCTAssertEqual(gesture.offset, 400, "no further to the right than the first window")
        gesture.add(-100, at: 0.1)
        XCTAssertEqual(gesture.offset, 300, "going back starts at once: the pull past the end is not kept")
        gesture.add(-2000, at: 0.2)
        XCTAssertEqual(gesture.offset, -800)
        XCTAssertEqual(gesture.speed, 0, accuracy: 0.001, "a flick that runs into the end does not carry on")
    }

    func testNewFingersGoOnFromWhereTheContentIsAndForgetTheSpeedOfTheOldSwipe() {
        var gesture = ScrubGesture()
        gesture.limit(to: -800 ... 400)
        gesture.add(-100, at: 0)
        gesture.add(-300, at: 0.05)   // a hard flick
        gesture.resume(at: -150)
        XCTAssertEqual(gesture.offset, -150)
        XCTAssertEqual(gesture.speed, 0)
        gesture.add(-30, at: 1)
        XCTAssertEqual(gesture.offset, -180, "the swipe goes on from there")
        gesture.resume(at: -5000)
        XCTAssertEqual(gesture.offset, -800, "and still within the first and the last window")
    }

    func testLimitsCutWhatTheFingersAlreadyDid() {
        var gesture = ScrubGesture()
        gesture.add(900, at: 0)
        gesture.limit(to: -400 ... 400)
        XCTAssertEqual(gesture.offset, 400)
    }

    func testWhereTheContentLandsIsWhereItIsOrFurtherAfterAFlick() {
        let slow = swipe([(-60, 0), (-60, 0.5)])
        XCTAssertEqual(slow.landing, -120)
        let flick = swipe([(-100, 0), (-100, 0.05), (-100, 0.1)])   // 3000 pt/s
        XCTAssertLessThan(flick.landing, -300, "it goes on a little further than the fingers did")
    }

    func testAShortFastSwipeIsAFlickAndASlowOrBackwardOneIsNot() {
        XCTAssertTrue(swipe([(-40, 0), (-40, 0.02), (-40, 0.04)]).isFlick)
        XCTAssertFalse(swipe([(-40, 0), (-40, 0.5)]).isFlick, "too slow")
        XCTAssertFalse(swipe([(-10, 0), (-10, 0.01)]).isFlick, "too short")
        XCTAssertFalse(swipe([(-200, 0), (-50, 0.1), (60, 0.2), (80, 0.25)]).isFlick, "the fingers came back")
    }

    func testAFlickAfterCatchingTheContentCountsFromWhereTheFingersTookHoldAgain() {
        var gesture = swipe([(-300, 0), (-300, 0.5)])    // a long swipe to the left, then the fingers lift
        gesture.resume(at: -600)                          // they catch the glide: the content is taken far to the left of where it began
        gesture.add(60, at: 1.00)
        gesture.add(60, at: 1.02)
        gesture.add(60, at: 1.04)                         // and flick back to the right
        XCTAssertTrue(gesture.isFlick, "a flick back is a flick however far the content already was from the start")
    }
}
