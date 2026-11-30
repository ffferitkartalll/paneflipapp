import SwiftUI

/// How much of a card's edge and shadow shows: as much as of the grid (`AppearOpacity`), and none on the card the zone's own edge follows (`ZoneWindowsModel.edgeCard`,
/// `ZoneFrames.follow`): that card has the zone's edge round it, not one of its own; while a card is carried, and until it has settled (`ZoneWindowsModel.accentHeld`), the card has its own like any card (the zone's edge leaves, `ZoneEdgeView`), so that the card carried goes over it.
struct CardEdgeOpacity: ViewModifier {
    let model: ZoneWindowsModel
    let card: String

    func body(content: Content) -> some View {
        let value = model.edgeCard == card && !model.accentHeld ? 0 : model.appear
        content.opacity(value)
    }
}
