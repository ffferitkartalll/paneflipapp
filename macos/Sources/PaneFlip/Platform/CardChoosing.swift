import CoreGraphics

/// The keys' and the search's click on a card, told ahead to who puts its window in place first.
protocol CardChoosing: AnyObject {
    /// Told before a click is posted: true when a window is being moved for the card there, and the click is posted once that is done (`CardChoice`).
    var choosing: ((CGPoint, @escaping () -> Void) -> Bool)? { get set }
}
