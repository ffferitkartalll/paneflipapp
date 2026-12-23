import CoreGraphics

/// The cards of the open zone's Mission Control, pointed at without the mouse pointer.
protocol ZoneCardPointing {
    /// Where the cards of `windows` stand (global, top-left origin).
    func frames(of windows: [CGWindowID]) -> [CGWindowID: CGRect]
    /// The system's frame goes to the card at `point`, as for the mouse there; the pointer stays. `then` runs once the frame is at the card, or when it could
    /// not be got there.
    func hover(at point: CGPoint, then: @escaping () -> Void)
    /// A click on the card at `point`; the pointer stays.
    func click(at point: CGPoint)
    /// The windows of the icons and names under the cards.
    func labels() -> [CGWindowID: CGRect]
    /// The system's frames round cards.
    func outlines() -> [CGWindowID: CGRect]
    /// Where the cards of `windows` are drawn now, those off every display too.
    func rects(of windows: [CGWindowID]) -> [CGWindowID: CGRect]
    /// How large the cards of `windows` are drawn now, wherever they are.
    func sizes(of windows: [CGWindowID]) -> [CGWindowID: CGSize]
}
