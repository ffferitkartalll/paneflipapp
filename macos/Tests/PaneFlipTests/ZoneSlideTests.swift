import XCTest
import CoreGraphics
import PaneFlipCore

final class ZoneSlideTests: XCTestCase {
    private let front = CGRect(x: 100, y: 0, width: 200, height: 100)
    private let left = CGRect(x: -199, y: 0, width: 200, height: 100)
    private let right = CGRect(x: 999, y: 0, width: 200, height: 100)
    private let warps = FakeWindowWarps()
    private var standing: [CGWindowID: CGRect] = [:]
    private var tick: (() -> Bool)?
    private var time: TimeInterval = 0
    private var allowed = true

    private lazy var slide = ZoneSlide(
        warps: warps, frames: { [unowned self] _ in standing },
        screen: { _ in ScreenInfo(key: "1", name: "1", size: CGSize(width: 1000, height: 600), cocoaFrame: CGRect(x: 0, y: 0, width: 1000, height: 600),
                              cocoaVisibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 600), axVisible: CGRect(x: 0, y: 0, width: 1000, height: 600)) },
        metronome: { [unowned self] _, tick in self.tick = tick }, isAllowed: { [unowned self] in allowed }, now: { [unowned self] in time }, later: { $0() })

    private func slideTwo() -> Set<CGWindowID> { slide.slide(2, to: front, left: left, right: right, others: [1: left]) }

    func testBothWindowsSlideAtOnceAndLand() {
        standing = [1: front, 2: right]
        XCTAssertEqual(slideTwo(), [1, 2])
        time = 0.1
        XCTAssertEqual(tick?(), true)
        let middle = Dictionary(uniqueKeysWithValues: (warps.last ?? []).map { ($0.window, $0.target.minX) })
        XCTAssertTrue(middle[1]! < 100 && middle[1]! > -199)
        XCTAssertTrue(middle[2]! > 100 && middle[2]! < 999)
        time = 0.3
        XCTAssertEqual(tick?(), false)
        XCTAssertEqual(Set((warps.last ?? []).map(\.target)), [front, left])
        XCTAssertEqual(warps.landings, 1)
    }

    func testInTurnTheComingOneWaitsForTheLeavingOne() {
        standing = [1: front, 2: right]
        _ = slide.slide(2, to: front, left: left, right: right, others: [1: left], arrivingFrom: right.origin, inTurn: true)
        time = 0.2
        XCTAssertEqual(tick?(), true)
        XCTAssertEqual(warps.last?.first { $0.window == 2 }?.target.minX, right.minX)
        time = 0.45
        XCTAssertEqual(tick?(), false)
        XCTAssertEqual(warps.last?.first { $0.window == 2 }?.target, front)
    }

    func testAClosedWindowLeavesOnlyTheIncomingOne() {
        standing = [2: left]
        XCTAssertEqual(slide.slide(2, to: front, left: left, right: right, others: [:]), [2])
    }

    func testNothingSlidesWhenNotAllowedOrTheIncomingDoesNotWaitAtTheEdge() {
        standing = [1: front, 2: front.offsetBy(dx: 30, dy: 0)]
        XCTAssertEqual(slideTwo(), [])
        standing = [1: front, 2: right]
        allowed = false
        XCTAssertEqual(slideTwo(), [])
        XCTAssertTrue(warps.sent.isEmpty)
    }

    /// A display with others on both sides has no waiting places.
    func testNoWaitingPlaceNoSlide() {
        standing = [2: right]
        XCTAssertEqual(slide.slide(2, to: front, left: nil, right: nil, others: [:]), [])
    }

    func testAHeldZoneClearsTheWarpsAndAFailedLandingIsReported() {
        var stranded: [Set<CGWindowID>] = []
        slide.onStranded = { stranded.append($0) }
        standing = [1: front, 2: right]
        _ = slideTwo()
        time = 0.3
        _ = tick?()   // the fake landing moves nothing
        XCTAssertEqual(stranded, [[1, 2]])
        _ = slideTwo()
        slide.isHeld = { true }
        _ = tick?()
        XCTAssertEqual(warps.last, [])
        XCTAssertEqual(stranded, [[1, 2], [1, 2]])
    }

    func testAScrollThatTakesOverEndsTheSlideWithoutLanding() {
        standing = [1: front, 2: right]
        _ = slideTwo()
        slide.isTakenOver = { true }
        XCTAssertEqual(tick?(), false)
        XCTAssertEqual(warps.landings, 0)
    }
}
