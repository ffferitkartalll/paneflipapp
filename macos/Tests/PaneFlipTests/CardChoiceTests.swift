import XCTest
import CoreGraphics

final class CardChoiceTests: XCTestCase {
    private var drags: FakeCardDrags!
    private var screens: FakeScreens!
    private var choice: CardChoice!
    private var fetched: [CGWindowID] = []
    private var open = true
    private var done: [() -> Void] = []

    override func setUp() {
        let cards = FakeZoneCards()
        cards.shown = [1: CGRect(x: 0, y: 0, width: 100, height: 100)]
        drags = FakeCardDrags()
        screens = FakeScreens()
        choice = CardChoice(cards: cards, drags: drags, screens: screens, isOpen: { [unowned self] in open }, windows: { [1] },
                            fetch: { [unowned self] id, then in fetched.append(id); done.append(then); return true })
        choice.start()
    }

    func testAChoiceFetchesTheWindowOfTheCardUnderThePoint() {
        var clicked = false
        XCTAssertTrue(choice.choose(at: CGPoint(x: 50, y: 50)) { clicked = true })
        XCTAssertEqual(fetched, [1])
        XCTAssertFalse(clicked, "not before the window stands in its zone")
        done.forEach { $0() }
        XCTAssertTrue(clicked)
        XCTAssertFalse(choice.choose(at: CGPoint(x: 500, y: 500)) {}, "no card there")
        XCTAssertEqual(fetched, [1])
    }

    func testTheMouseGoingDownFetchesOnlyWhileMissionControlIsOpen() {
        screens.pointerAX = CGPoint(x: 50, y: 50)
        open = false
        drags.down?()
        XCTAssertTrue(fetched.isEmpty)
        open = true
        drags.down?()
        XCTAssertEqual(fetched, [1])
    }
}
