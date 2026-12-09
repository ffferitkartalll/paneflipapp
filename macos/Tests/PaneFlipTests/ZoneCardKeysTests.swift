import XCTest
import CoreGraphics
import PaneFlipCore

final class ZoneCardKeysTests: XCTestCase {
    private var cards: FakeZoneCards!
    private var screens: FakeScreens!
    private var keys: ZoneCardKeys!
    /// Two cards side by side and one below the right one.
    private let left = CGRect(x: 0, y: 0, width: 100, height: 100), right = CGRect(x: 200, y: 10, width: 100, height: 100), below = CGRect(x: 200, y: 200, width: 100, height: 100)

    override func setUp() {
        cards = FakeZoneCards()
        cards.shown = [1: left, 2: right, 3: below]
        screens = FakeScreens()
        screens.pointerAX = CGPoint(x: 500, y: 500)
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2, 3] })
    }

    private func centre(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }

    func testTheArrowsGoFromCardToCardAndReturnClicksTheFramedOne() {
        keys.handle(.key(.move(.right)))   // the first one
        keys.handle(.key(.move(.right)))
        keys.handle(.key(.move(.down)))
        keys.handle(.key(.move(.down)))   // none that way: it stays
        XCTAssertEqual(cards.hovers, [centre(left), centre(right), centre(below), centre(below)])
        keys.handle(.key(.confirm))
        XCTAssertEqual(cards.clicks, [centre(below)])
    }

    func testTheKeysStartFromTheCardUnderThePointer() {
        screens.pointerAX = CGPoint(x: 250, y: 50)
        keys.handle(.key(.move(.down)))
        XCTAssertEqual(cards.hovers, [centre(below)])
        screens.pointerAX = CGPoint(x: 50, y: 50)   // the mouse took the frame along
        keys.handle(.key(.confirm))
        XCTAssertEqual(cards.clicks, [centre(left)])
    }

    func testReturnWithNoFramedCardDoesNothingAndAnotherKeyForgets() {
        keys.handle(.key(.confirm))
        keys.handle(.key(.move(.right)))
        keys.handle(.key(.cancel))
        keys.handle(.key(.confirm))
        XCTAssertEqual(cards.clicks, [])
    }
}
