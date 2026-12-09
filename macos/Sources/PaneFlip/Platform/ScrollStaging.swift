import CoreGraphics
import Foundation
import PaneFlipCore

/// Moves the windows in front in the zones of a screen as the layout is scrolled: the windows themselves, every frame, never pictures of them.
protocol ScrollStaging: AnyObject {
    /// The windows go with the layout from now on; `covered` runs once they are ready to be moved. `screen` and `side` (the sides its windows wait at) are the display the layout is on.
    func begin(windows: [ScrollWindow], on screen: ScreenInfo, side: Parking.Sides, covered: @escaping () -> Void)
    /// Moves the windows to where their zones stand `shift` points right of where they began (negative: left), at once.
    func follow(shift: CGFloat)
    /// Moves the windows along a glide: `shift` says how far they stand at a moment (on the clock of `CFAbsoluteTimeGetCurrent`). Asked again at every refresh while the
    /// layout glides; a stage that can draws every refresh by itself until the next call to this, `follow` or `finish`.
    func glide(_ shift: @escaping (TimeInterval) -> CGFloat)
    /// The windows are about to be put in their zones: a stage that can puts them there itself, at once, where it drew them, and says so (true). Those must not be
    /// moved again: an app that has not heard of the move yet takes a move of its own as one from where it thinks the window stands, and sends it off by as much.
    func land() -> Bool
    /// The windows stand where they belong; `completion` runs when the stage has let go of them.
    func finish(completion: @escaping () -> Void)
    /// The scroll goes on after all: a `finish` that is under way is called off and its `completion` does not run.
    func keep()
}
