import CoreGraphics

/// A card of Mission Control chosen, by the mouse going down on it or by a click posted for the keys or the search: its window, waiting at the display's edge,
/// is put in its zone first, so the card lands in the zone and not at the edge.
final class CardChoice {
    private let cards: ZoneCardPointing
    private let drags: CardDragWatching
    private let screens: ScreenProviding
    private let isOpen: () -> Bool
    private let windows: () -> [CGWindowID]
    /// Puts a window in its zone; true when it was waiting elsewhere, and the second argument runs once it stands there (`StackCoordinator.fetchToZone`).
    private let fetch: (CGWindowID, @escaping () -> Void) -> Bool

    init(cards: ZoneCardPointing, drags: CardDragWatching, screens: ScreenProviding, isOpen: @escaping () -> Bool, windows: @escaping () -> [CGWindowID],
         fetch: @escaping (CGWindowID, @escaping () -> Void) -> Bool) {
        self.cards = cards
        self.drags = drags
        self.screens = screens
        self.isOpen = isOpen
        self.windows = windows
        self.fetch = fetch
    }

    /// Listens to the left button: the window of the card it goes down on is fetched at once.
    func start() {
        drags.start(down: { [weak self] in
            guard let self, isOpen() else { return }
            _ = choose(at: screens.pointerAX, then: {})
        }, dragged: {}, up: {})
    }

    /// The window of the card at `point` goes to its zone; `then` runs once it stands there. True when it had to.
    func choose(at point: CGPoint, then: @escaping () -> Void) -> Bool {
        guard let card = cards.frames(of: windows()).first(where: { $0.value.contains(point) }) else { return false }
        return fetch(card.key, then)
    }
}
