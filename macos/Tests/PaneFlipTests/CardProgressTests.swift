import XCTest

final class CardProgressTests: XCTestCase {
    func testItFollowsTheCardInAndOutAndHoldsHalfWayUnderTheFingers() {
        var progress = CardProgress(home: 1000, card: 800)
        XCTAssertEqual(progress.progress(height: 1000, at: 0, touching: true), 0)
        XCTAssertEqual(progress.progress(height: 900, at: 0.1, touching: true), 0.5)
        XCTAssertEqual(progress.progress(height: 850, at: 5, touching: true), 0.75, "held: not taken for the end")
        // The card comes to rest higher than guessed: that is the end from then on.
        XCTAssertEqual(progress.progress(height: 850, at: 6, touching: false), 1)
        XCTAssertEqual(progress.card, 850)
        XCTAssertEqual(progress.progress(height: 925, at: 7, touching: false), 0.5)
        XCTAssertEqual(progress.progress(height: 1000, at: 8, touching: false), 0)
        // More windows in the zone than last time: far less shrink than learnt still ends all the way in.
        XCTAssertEqual(progress.progress(height: 950, at: 9, touching: false), 1.0 / 3, accuracy: 0.01)
        XCTAssertEqual(progress.progress(height: 950, at: 10, touching: false), 1)
    }
}
