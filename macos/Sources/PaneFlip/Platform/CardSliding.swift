import CoreGraphics

/// Draws cards of the layout's open Mission Control moved to the side; WindowManager itself draws them (the loader's code in it).
protocol CardSliding: AnyObject {
    /// These cards (windows, and WindowManager's own windows round them) are to be moved from where they are drawn now.
    func take(_ windows: [CGWindowID])
    /// The system's frames round cards: they go with the cards, wherever the system puts them.
    func takeFrames(_ windows: [CGWindowID])
    /// The cards of `area` (top-left coordinates) are to move: a frame the system makes there from now on goes with them.
    func begin(in area: CGRect)
    /// Draws the taken cards this far right of where they were taken.
    func move(by distance: CGFloat)
    /// The system is about to lay the cards out where they are going: it does so out of sight, and they go on being drawn as moved.
    func land(at distance: CGFloat)
    /// Lets go of every card at once: each is drawn where the system has it.
    func drop()
}
