import CoreGraphics

/// A card a zone's edge follows while a grid opens and closes (`ZoneFrames.follow`): where the edge may go (the panel is made that large first), and where the card stands
/// now, in Accessibility coordinates, with its corners and how far the grid has opened. Read in the body of `ZoneEdgeView`, so it is drawn again with the grid.
struct ZoneEdgeFollow {
    let area: CGRect
    /// The grid and the card, for the accent frames drawn over the edge (`CardAccentFrame`).
    let grid: ZoneWindowsModel
    let cardID: String
    let card: () -> (rect: CGRect, radius: CGFloat, appear: CGFloat)?
}
