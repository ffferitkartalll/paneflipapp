/// A mouse a test presses, moves and lifts by hand.
final class FakeCardDrags: CardDragWatching {
    private(set) var down: (() -> Void)?, dragged: (() -> Void)?, up: (() -> Void)?

    func start(down: @escaping () -> Void, dragged: @escaping () -> Void, up: @escaping () -> Void) { (self.down, self.dragged, self.up) = (down, dragged, up) }
    func stop() { (down, dragged, up) = (nil, nil, nil) }
}
