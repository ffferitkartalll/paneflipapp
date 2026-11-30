import SwiftUI

/// The edge and the shadow a zone carries (`ZoneFrames`): round the zone, or, while a grid of its windows opens and closes, round the card it follows as the card moves and
/// shrinks (`ZoneEdgeFollow`): the very same edge goes with the picture, its lines and shadow never scaled, its corners going from the zone's to the card's. A picture drawn
/// once for the corners (`CardEdgePicturing`), stretched.
struct ZoneEdgeView: View {
    /// The panel's area, in Accessibility coordinates: the zone or, while the edge follows a card of the grid of the whole layout, the display, with `CardEdge.margin` round it.
    let panel: CGRect
    let zone: CGRect
    let follow: ZoneEdgeFollow?
    let edges: CardEdgePicturing
    @Environment(\.displayScale) private var scale

    var body: some View {
        let card = follow?.card()
        let carried = follow?.grid.accentHeld ?? false   // while a card is carried the cards have edges of their own, so that it goes over them: none here
        let rect = (card?.rect ?? zone).offsetBy(dx: -panel.minX, dy: -panel.minY)
        let radius = card.map { ZoneCorner.radius + ($0.radius - ZoneCorner.radius) * $0.appear } ?? ZoneCorner.radius
        ZStack(alignment: .topLeading) {
            if !carried, let picture = edges.picture(radius: radius, scale: scale) {
                picture.view(around: rect.size).position(x: rect.midX, y: rect.midY)
            }
            if let follow, card != nil, !carried {   // the card's accent frames, over the edge
                CardAccentFrame(model: follow.grid, card: follow.grid.edgeCard ?? "", radius: radius).frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
            }
        }
        .frame(width: panel.width, height: panel.height, alignment: .topLeading)
    }
}
