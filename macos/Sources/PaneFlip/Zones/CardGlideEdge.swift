import SwiftUI

/// The corners, the edge and the shadow of a card as it moves (`CardEdge`, as the card draws them), at the size it has at that moment and never scaled with it: the lines
/// and the shadow stay as the zones carry them (`ZoneFrames`). The corners are the card's, as they are scaled. The edge is a picture drawn once for the corners
/// (`CardEdgePicturing`) and stretched: no shadow is blurred again at a step. Only when the zones carry an edge (`ZoneWindowsModel.edges`); else the card draws its own.
struct CardGlideEdge: ViewModifier {
    let model: ZoneWindowsModel
    let card: String
    /// The card's size and corners as they are drawn now.
    let size: CGSize
    let radius: CGFloat
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        if let edges = model.edges {
            // The card cuts its own corners (`ZoneWindowsCard`), scaled with it: a mask here would be drawn apart at every step of the slide and of the scroll.
            content
                .overlay {
                    if let picture = edges.picture(radius: radius, scale: scale) {
                        picture.view(around: size).modifier(CardEdgeOpacity(model: model, card: card))
                    }
                    // The accent frames over the edge; the card the zone's own edge follows has them over that edge (`ZoneEdgeView`).
                    if model.edgeCard != card {
                        CardAccentFrame(model: model, card: card, radius: radius).frame(width: size.width, height: size.height)
                    }
                }
        } else {
            content
        }
    }
}
