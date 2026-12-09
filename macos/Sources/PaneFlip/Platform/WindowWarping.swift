import CoreGraphics

/// Draws other apps' windows scaled, moved and cropped without a picture of them: the windows themselves stay live. Needs the Dock payload (system protection off far enough).
protocol WindowWarping: AnyObject {
    /// Draws exactly these windows warped; every other window that was warped goes back to normal. An empty list clears all.
    func warp(_ warps: [WindowWarp])
    /// Puts every warped window where it was last drawn and takes the warps off, in one update of the screen.
    func land()
}
