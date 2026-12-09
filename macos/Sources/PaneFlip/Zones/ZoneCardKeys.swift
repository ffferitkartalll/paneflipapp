import CoreGraphics
import PaneFlipCore

/// The arrow keys and Return in the zone's Mission Control: the arrows move the system's frame from card to card, Return clicks the framed one.
final class ZoneCardKeys {
    private let cards: ZoneCardPointing
    private let screens: ScreenProviding
    /// The windows of the zone shown.
    private let windows: () -> [CGWindowID]
    /// The card the keys framed last, and where the pointer was then: a pointer that moved since has taken the frame along.
    private var framed: (window: CGWindowID, pointer: CGPoint)?

    init(cards: ZoneCardPointing, screens: ScreenProviding, windows: @escaping () -> [CGWindowID]) {
        self.cards = cards
        self.screens = screens
        self.windows = windows
    }

    func handle(_ event: PlacementEvent) {
        // Any other key or a click ends the keys' choice (Escape closes Mission Control).
        guard case .key(let key) = event, key != .cancel, key != .remove else { framed = nil; return }
        let frames = cards.frames(of: windows())
        let pointer = screens.pointerAX
        let current = framed.flatMap { $0.pointer == pointer && frames[$0.window] != nil ? $0.window : nil }
            ?? frames.first { $0.value.contains(pointer) }?.key
        guard case .move(let direction) = key else {
            if let current, let rect = frames[current] { cards.click(at: CGPoint(x: rect.midX, y: rect.midY)) }
            framed = nil
            return
        }
        // Numbered in reading order: the first one is where the keys start, and the number settles two cards equally near.
        let ordered = frames.sorted { ($0.value.minY, $0.value.minX) < ($1.value.minY, $1.value.minX) }
        let numbered = ordered.enumerated().map { (id: $0.element.key, rect: $0.element.value, number: $0.offset + 1) }
        let next: CGWindowID?
        if let from = numbered.first(where: { $0.id == current }) {
            next = ZoneNeighbour.nearest(to: from.rect, number: from.number, among: numbered, toward: direction) ?? from.id
        } else {
            next = numbered.first?.id
        }
        guard let next, let rect = frames[next] else { return }
        framed = (next, pointer)
        cards.hover(at: CGPoint(x: rect.midX, y: rect.midY))
    }
}
