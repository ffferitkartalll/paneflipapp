import CoreGraphics
import PaneFlipCore

/// The arrow keys and Return in the zone's and the layout's Mission Control: the arrows move the system's frame from card to card, Return clicks the framed
/// one, and in the layout Left and Right also turn the display to a card beyond its edge.
final class ZoneCardKeys {
    private let cards: ZoneCardPointing
    private let screens: ScreenProviding
    /// The windows of the zone shown.
    private let windows: () -> [CGWindowID]
    /// The windows beside `window` on its display, toward a direction: those in view first, then those beyond the edge, rest by rest.
    private let beside: (CGWindowID, ZoneDirection) -> [[CGWindowID]]
    /// Turns the display to the window's card when it lies beyond the edge.
    private let reach: (CGWindowID) -> Void
    /// Runs what it is given once the cards have come to rest, with what lets them go.
    private let onceStill: (@escaping (@escaping () -> Void) -> Void) -> Void
    /// The card the keys framed last, and where the pointer was then: a pointer that moved since has taken the frame along.
    private var framed: (window: CGWindowID, pointer: CGPoint)?
    /// What the last key asked for once the cards are still, given what lets them go.
    private var waiting: ((@escaping () -> Void) -> Void)?
    /// The keys pressed during a turn that need the cards at rest, in order.
    private var later: [PlacementEvent] = []

    init(cards: ZoneCardPointing, screens: ScreenProviding, windows: @escaping () -> [CGWindowID],
         beside: @escaping (CGWindowID, ZoneDirection) -> [[CGWindowID]] = { _, _ in [] }, reach: @escaping (CGWindowID) -> Void = { _ in },
         onceStill: @escaping (@escaping (@escaping () -> Void) -> Void) -> Void = { $0({}) }) {
        self.cards = cards
        self.screens = screens
        self.windows = windows
        self.beside = beside
        self.reach = reach
        self.onceStill = onceStill
    }

    func handle(_ event: PlacementEvent) {
        // Any other key or a click ends the keys' choice (Escape closes Mission Control).
        guard case .key(let key) = event, key != .cancel else { framed = nil; waiting = nil; later = []; return }
        if !later.isEmpty { later.append(event); return }
        let seen = cards.frames(of: windows())
        let pointer = screens.pointerAX
        // While a display turns, the framed card may still be out of sight.
        let current = framed.flatMap { $0.pointer == pointer && (waiting != nil || seen[$0.window] != nil) ? $0.window : nil }
            ?? seen.first { $0.value.contains(pointer) }?.key
        guard case .move(let direction) = key else {
            if let current {
                // The hover first, then let go and click: else the old frame would flash before Mission Control closes. At rest the card is framed
                // already, so this costs one look.
                onceSettled { [weak self] letGo in
                    guard let self, let point = self.middle(of: current) else { return letGo() }
                    let cards = self.cards
                    cards.hover(at: point, then: {
                        letGo()
                        cards.click(at: point)
                    })
                }
            }
            framed = nil
            return
        }
        // During a turn only the display's own groups may answer: against cards that do not move with it the choice would be wrong, so the key waits.
        let turning = waiting != nil
        guard let next = next(from: current, toward: direction, seen: seen, ownGroupsOnly: turning) else {
            if turning { later.append(event) }
            return
        }
        framed = (next, pointer)
        reach(next)
        onceSettled { [weak self] letGo in
            guard let self, let point = self.middle(of: next) else { return letGo() }
            self.cards.hover(at: point, then: letGo)
        }
    }

    /// The middle of the window's card, when it stands.
    private func middle(of window: CGWindowID) -> CGPoint? {
        cards.frames(of: [window])[window].map { CGPoint(x: $0.midX, y: $0.midY) }
    }

    /// Acts at the middle of the window's card once the cards are still (only for the last key pressed), given what lets them go.
    private func onceSettled(_ act: @escaping (@escaping () -> Void) -> Void) {
        // One registration for an arrival: a key replayed at it may start a new turn, whose act the same closure must not run twice.
        let registered = waiting != nil
        waiting = act
        guard !registered else { return }
        onceStill { [weak self] letGo in
            guard let self else { return letGo() }
            let act = waiting
            waiting = nil
            // Keys wait: the frame goes on with them, not over a card on the way (a missed letGo is bounded by the hold).
            guard later.isEmpty else {
                let queued = later
                later = []
                queued.forEach { self.handle($0) }
                return
            }
            act?(letGo)
        }
    }

    /// To the left and right the cards of the framed one's display come first, those in view before those beyond its edge, then the ones in sight anywhere; up and
    /// down only the ones in sight.
    private func next(from current: CGWindowID?, toward direction: ZoneDirection, seen: [CGWindowID: CGRect], ownGroupsOnly: Bool = false) -> CGWindowID? {
        // The first one in reading order is where the keys start.
        guard let current else { return seen.min { ($0.value.minY, $0.value.minX) < ($1.value.minY, $1.value.minX) }?.key }
        let groups = direction == .left || direction == .right ? beside(current, direction) : []
        let rects = cards.rects(of: Array(Set(groups.flatMap { $0 } + [current]))).merging(seen) { _, seen in seen }
        guard let from = rects[current] else { return nil }
        for group in groups + (ownGroupsOnly ? [] : [Array(seen.keys)]) {
            // Numbered in reading order: the number settles two cards equally near.
            let ordered = rects.filter { $0.key == current || group.contains($0.key) }.sorted { ($0.value.minY, $0.value.minX) < ($1.value.minY, $1.value.minX) }
            let numbered = ordered.enumerated().map { (id: $0.element.key, rect: $0.element.value, number: $0.offset + 1) }
            guard let number = numbered.first(where: { $0.id == current })?.number else { continue }
            if let next = ZoneNeighbour.nearest(to: from, number: number, among: numbered, toward: direction) { return next }
        }
        return ownGroupsOnly ? nil : current
    }
}
