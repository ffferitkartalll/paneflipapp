import SwiftUI

/// The frames in the accent colour round a card of a grid: the card with the focus (the window in front) has the thickness of the frame that shows where the focus went
/// between zones, the card to be chosen (under the pointer, or where the arrow keys went) twice that; they come and go softly, and with the cards. Always drawn over the
/// card's edge: by the card itself (`ZoneWindowsCard`), over the edge stretched round it (`CardGlideEdge`), or over the zone's own edge that follows it (`ZoneEdgeView`).
struct CardAccentFrame: View {
    let model: ZoneWindowsModel
    let card: String
    let radius: CGFloat
    /// The frame stays in the card while it fades out.
    @State private var mounted = false

    var body: some View {
        // While a card is carried, and until it has settled, no card has a frame: they fade away as it is taken up and come back softly.
        let focused = model.highlighted == card && !model.accentHeld, pointed = (model.pointed == card || (focused && !(model.chosenAnywhere ?? (model.pointed != nil)))) && !model.accentHeld
        // Only a card with a frame (or one fading out) has it: the others have nothing to draw or to follow the slide with.
        ZStack {
            if focused || pointed || mounted {
                RoundedRectangle(cornerRadius: radius).strokeBorder(AppAccent.color, lineWidth: pointed ? 2 * ZoneFlash.lineWidth : ZoneFlash.lineWidth)
                    .opacity(focused || pointed ? 1 : 0)
                    .opacity(model.settled ? 1 : 0)   // as the titles and the buttons: with the grid open and at rest, not along the slide
                    .transition(.opacity)
                    .task(id: focused || pointed) { await keep(focused || pointed) }
            }
        }
        .animation(.easeOut(duration: 0.15), value: focused)
        .animation(.easeOut(duration: 0.15), value: pointed)
        .animation(.easeOut(duration: 0.12), value: model.settled)
        .allowsHitTesting(false)
    }

    /// Mounted while shown, taken away once its fade has run out (a show meanwhile cancels that).
    private func keep(_ shown: Bool) async {
        guard !shown else { return mounted = true }
        try? await Task.sleep(for: .seconds(0.15))
        if !Task.isCancelled { mounted = false }
    }
}
