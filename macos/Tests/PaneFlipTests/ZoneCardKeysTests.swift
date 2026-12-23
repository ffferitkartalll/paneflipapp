import XCTest
import CoreGraphics
import PaneFlipCore

final class ZoneCardKeysTests: XCTestCase {
    private var cards: FakeZoneCards!
    private var screens: FakeScreens!
    private var keys: ZoneCardKeys!
    /// The `onceStill` closures collected, run by hand.
    private typealias Wait = (@escaping () -> Void) -> Void
    private var settles: [Wait] = []
    /// Two cards side by side and one below the right one.
    private let left = CGRect(x: 0, y: 0, width: 100, height: 100), right = CGRect(x: 200, y: 10, width: 100, height: 100), below = CGRect(x: 200, y: 200, width: 100, height: 100)

    override func setUp() {
        cards = FakeZoneCards()
        cards.shown = [1: left, 2: right, 3: below]
        screens = FakeScreens()
        screens.pointerAX = CGPoint(x: 500, y: 500)
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2, 3] })
        settles = []
    }

    private func centre(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }

    /// Runs the collected `onceStill` closures, including those they register: each is taken out before it runs, as it may add another.
    private func drain() {
        while !settles.isEmpty {
            let next = settles.removeFirst()
            next({})
        }
    }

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

    func testRightFromTheLastCardInViewGoesToTheCardBeyondTheEdge() {
        let beyond = CGRect(x: 400, y: 10, width: 100, height: 100)
        cards.shown = [1: left, 2: right]
        cards.beyond = [3: beyond]
        screens.pointerAX = centre(right)
        var asked: [CGWindowID] = []
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2, 3] }, beside: { window, _ in window == 2 ? [[2, 3]] : [] },
                            reach: { asked.append($0) }, onceStill: { [weak self] in self?.settles.append($0) })

        keys.handle(.key(.move(.right)))

        XCTAssertEqual(asked, [3])
        XCTAssertEqual(cards.hovers, [], "not before the display has turned")
        cards.beyond = [:]
        cards.shown[3] = beyond
        settles.forEach { $0({}) }
        XCTAssertEqual(cards.hovers, [centre(beyond)])
    }

    func testACardInViewThatDoesNotFaceTheFramedOneComesBeforeACardBeyondTheEdgeThatDoes() {
        let under = CGRect(x: 200, y: 300, width: 100, height: 100), facing = CGRect(x: 200, y: 10, width: 100, height: 100)
        cards.shown = [1: left, 2: under]
        cards.beyond = [3: facing]
        screens.pointerAX = centre(left)
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2, 3] }, beside: { _, _ in [[1, 2], [1, 2, 3]] })

        keys.handle(.key(.move(.right)))

        XCTAssertEqual(cards.hovers, [centre(under)])
    }

    func testTheOwnDisplaysCardBeyondTheEdgeComesBeforeAnotherDisplaysCardInSight() {
        let beyondOwn = CGRect(x: 200, y: 10, width: 100, height: 100), other = CGRect(x: 600, y: 10, width: 100, height: 100)
        cards.shown = [1: left, 2: other]
        cards.beyond = [3: beyondOwn]
        screens.pointerAX = centre(left)
        var asked: [CGWindowID] = []
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2, 3] }, beside: { window, _ in window == 1 ? [[1], [1, 3]] : [] },
                            reach: { asked.append($0) }, onceStill: { [weak self] in self?.settles.append($0) })

        keys.handle(.key(.move(.right)))

        XCTAssertEqual(asked, [3])
        XCTAssertEqual(cards.hovers, [], "the own display's card is beyond the edge: the display turns first")
        cards.beyond = [:]
        cards.shown[3] = beyondOwn
        settles.forEach { $0({}) }
        XCTAssertEqual(cards.hovers, [centre(beyondOwn)])

        keys.handle(.key(.move(.right)))   // no more groups: the other display's card, in sight, is reached
        settles.last?({})

        XCTAssertEqual(cards.hovers, [centre(beyondOwn), centre(other)])
    }

    func testDownNeverGoesToACardBeyondTheEdge() {
        cards.shown = [1: left]
        cards.beyond = [3: CGRect(x: 0, y: 200, width: 100, height: 100)]
        screens.pointerAX = centre(left)
        var asked: [CGWindowID] = []
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 3] }, beside: { _, _ in [[1, 3]] }, reach: { asked.append($0) })

        keys.handle(.key(.move(.down)))

        XCTAssertEqual(cards.hovers, [centre(left)])
        XCTAssertEqual(asked, [1], "only the framed card: no turn for a card beyond the edge")
    }

    func testTwoQuickRightsHoverOnlyTheLastCardAfterBothTurns() {
        let second = CGRect(x: 200, y: 10, width: 100, height: 100), third = CGRect(x: 400, y: 10, width: 100, height: 100)
        cards.shown = [1: left]
        cards.beyond = [2: second, 3: third]
        screens.pointerAX = centre(left)
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2, 3] }, beside: { window, _ in window == 1 ? [[1, 2]] : [[2, 3]] },
                            reach: { _ in }, onceStill: { [weak self] in self?.settles.append($0) })

        keys.handle(.key(.move(.right)))
        keys.handle(.key(.move(.right)))
        cards.beyond = [:]
        cards.shown[2] = second
        cards.shown[3] = third

        XCTAssertEqual(cards.hovers, [])
        settles.forEach { $0({}) }
        XCTAssertEqual(cards.hovers, [centre(third)], "only the last key's card")
        XCTAssertFalse(cards.hovers.contains(centre(second)))
    }

    func testReturnDuringATurnClicksTheFramedCardAfterTheSettle() {
        let second = CGRect(x: 200, y: 10, width: 100, height: 100)
        cards.shown = [1: left]
        cards.beyond = [2: second]
        screens.pointerAX = centre(left)
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2] }, beside: { _, _ in [[1, 2]] }, reach: { _ in },
                            onceStill: { [weak self] in self?.settles.append($0) })

        keys.handle(.key(.move(.right)))
        keys.handle(.key(.confirm))
        cards.beyond = [:]
        cards.shown[2] = second

        XCTAssertEqual(cards.clicks, [])
        settles.forEach { $0({}) }
        XCTAssertEqual(cards.hovers, [centre(second)], "the hover comes first")
        XCTAssertEqual(cards.clicks, [centre(second)])
    }

    func testCancelDuringATurnHoversAndClicksNothing() {
        let second = CGRect(x: 200, y: 10, width: 100, height: 100)
        cards.shown = [1: left]
        cards.beyond = [2: second]
        screens.pointerAX = centre(left)
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2] }, beside: { _, _ in [[1, 2]] }, reach: { _ in },
                            onceStill: { [weak self] in self?.settles.append($0) })

        keys.handle(.key(.move(.right)))
        keys.handle(.key(.cancel))
        cards.beyond = [:]
        cards.shown[2] = second
        settles.forEach { $0({}) }

        XCTAssertEqual(cards.hovers, [])
        XCTAssertEqual(cards.clicks, [])
    }

    func testAMarkWindowBeyondTheEdgeIsNeverChosen() {
        cards.shown = [1: left]
        cards.beyond = [99: CGRect(x: 100_000, y: 0, width: 1000, height: 1000)]
        screens.pointerAX = centre(left)
        var asked: [CGWindowID] = []
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 99] }, beside: { _, _ in [[1]] }, reach: { asked.append($0) })

        keys.handle(.key(.move(.right)))

        XCTAssertEqual(cards.hovers, [centre(left)])
        XCTAssertFalse(asked.contains(99))
    }

    func testALeftDuringATurnThatNoOwnGroupAnswersWaitsForTheOtherDisplay() {
        let second = CGRect(x: 200, y: 10, width: 100, height: 100), other = CGRect(x: -300, y: 10, width: 100, height: 100)
        cards.shown = [1: left]
        cards.beyond = [2: second]
        screens.pointerAX = centre(left)
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2, 3] },
                            beside: { window, direction in direction == .right && window == 1 ? [[1, 2]] : [[window]] },
                            onceStill: { [weak self] in self?.settles.append($0) })

        keys.handle(.key(.move(.right)))   // 2, a turn
        keys.handle(.key(.move(.left)))    // no own group answers: it waits
        XCTAssertEqual(cards.hovers, [])
        cards.beyond = [:]
        cards.shown = [2: second, 3: other]
        drain()
        XCTAssertEqual(cards.hovers.last, centre(other))
    }

    func testADownDuringATurnWaitsForTheCardBelow() {
        let second = CGRect(x: 200, y: 10, width: 100, height: 100), below = CGRect(x: 200, y: 200, width: 100, height: 100)
        cards.shown = [1: left]
        cards.beyond = [2: second]
        screens.pointerAX = centre(left)
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2, 4] }, beside: { window, _ in window == 1 ? [[1, 2]] : [] },
                            onceStill: { [weak self] in self?.settles.append($0) })

        keys.handle(.key(.move(.right)))
        keys.handle(.key(.move(.down)))    // the card below is not in sight yet: it waits
        cards.beyond = [:]
        cards.shown = [2: second, 4: below]
        drain()
        XCTAssertEqual(cards.hovers.last, centre(below))
    }

    func testADownAndReturnDuringATurnClickTheCardBelow() {
        let second = CGRect(x: 200, y: 10, width: 100, height: 100), below = CGRect(x: 200, y: 200, width: 100, height: 100)
        cards.shown = [1: left]
        cards.beyond = [2: second]
        cards.holdsHovers = true
        screens.pointerAX = centre(left)
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2, 4] }, beside: { window, _ in window == 1 ? [[1, 2]] : [] },
                            onceStill: { [weak self] in self?.settles.append($0) })

        keys.handle(.key(.move(.right)))
        keys.handle(.key(.move(.down)))
        keys.handle(.key(.confirm))
        cards.beyond = [:]
        cards.shown = [2: second, 4: below]
        drain()
        XCTAssertEqual(cards.hovers, [centre(below)])
        XCTAssertEqual(cards.clicks, [], "the click waits for the hover")
        cards.heldHovers.last?.then()
        XCTAssertEqual(cards.clicks, [centre(below)])
    }

    func testAQueuedKeyThatStartsATurnHoversOnlyAfterTheSecondArrival() {
        let second = CGRect(x: 200, y: 10, width: 100, height: 100), third = CGRect(x: 400, y: 10, width: 100, height: 100)
        cards.shown = [1: left]
        cards.beyond = [2: second]
        screens.pointerAX = centre(left)
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2, 3] }, beside: { window, _ in window == 1 ? [[1, 2]] : [[2, 3]] },
                            onceStill: { [weak self] in self?.settles.append($0) })

        keys.handle(.key(.move(.right)))   // 2, a turn
        keys.handle(.key(.move(.right)))   // 3 is not among the cards yet: it waits
        XCTAssertEqual(cards.hovers, [])
        cards.beyond = [:]
        cards.shown = [1: left, 2: second, 3: third]
        settles[0]({})
        XCTAssertEqual(cards.hovers, [], "the frame goes on with the queued key, not over a card on the way")
        settles[1]({})
        XCTAssertEqual(cards.hovers.last, centre(third))
    }

    func testCancelDuringATurnForgetsAQueuedKeyAndTheNextKeyRegistersAgain() {
        let second = CGRect(x: 200, y: 10, width: 100, height: 100)
        cards.shown = [1: left]
        cards.beyond = [2: second]
        screens.pointerAX = centre(left)
        keys = ZoneCardKeys(cards: cards, screens: screens, windows: { [1, 2] }, beside: { window, _ in window == 1 ? [[1, 2]] : [] },
                            onceStill: { [weak self] in self?.settles.append($0) })

        keys.handle(.key(.move(.right)))
        keys.handle(.key(.move(.left)))    // queued
        keys.handle(.key(.cancel))
        cards.beyond = [:]
        cards.shown[2] = second
        settles[0]({})
        XCTAssertEqual(cards.hovers, [])
        XCTAssertEqual(cards.clicks, [])

        keys.handle(.key(.move(.right)))
        XCTAssertEqual(settles.count, 2, "the next key registers anew")
        settles[1]({})
        XCTAssertEqual(cards.hovers, [centre(second)])
    }
}
