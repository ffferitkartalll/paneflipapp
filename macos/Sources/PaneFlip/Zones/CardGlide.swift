import SwiftUI

/// Takes a card from over its window to its cell as the grid opens (and back): scaled to the window's shape and size at first, then to the cell's. `ZoneWindowsModel.appear` is read
/// here, so that at every step of the slide only this small body is worked out, not the whole grid of the zone.
struct CardGlide: ViewModifier {
    let model: ZoneWindowsModel
    let card: String
    let cell: CGRect
    /// Where the window stands (in the zone); none for a card with no window: it comes into being in its cell, fading in.
    let from: CGRect?
    let carried: Bool
    /// The grid of the whole layout draws a card it carries itself.
    let hidden: Bool

    func body(content: Content) -> some View {
        let appear = model.appear, size = cell.size
        let glide = ZoneWindowsModel.glide(cell: cell, from: from, appear: appear, carried: false, carriedAt: .zero)
        let place = glide.centre
        let scale = CGSize(width: carried ? 1.04 : glide.scale.width, height: carried ? 1.04 : glide.scale.height)
        content
            .scaleEffect(x: scale.width, y: scale.height)
            .modifier(CardGlideEdge(model: model, card: card, size: CGSize(width: size.width * scale.width, height: size.height * scale.height),
                                    radius: ZoneWindowsCard.radius(of: model.pictures[card], in: size) * (scale.width + scale.height) / 2))
            .animation(.easeOut(duration: 0.15), value: carried)   // the card grows as it is taken up, not at once
            .opacity(hidden ? 0 : (from == nil ? appear : 1))
            // Placed in its cell once, moved from there by an offset: `position` would be laid out again for every card at every step of the slide, an offset is only drawn.
            .position(x: cell.midX, y: cell.midY)
            .offset(x: (carried ? model.carriedAt.x : place.x) - cell.midX, y: (carried ? model.carriedAt.y : place.y) - cell.midY)
    }
}
