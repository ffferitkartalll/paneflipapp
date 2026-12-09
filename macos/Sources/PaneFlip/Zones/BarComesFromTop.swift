import SwiftUI

/// Brings the search bar into the room made for it from the top edge of the display, as the layout opens (`LayoutSearchPlace.appear`).
struct BarComesFromTop: ViewModifier {
    let place: LayoutSearchPlace

    func body(content: Content) -> some View {
        content.offset(y: -(1 - place.appear) * (place.top + LayoutGridSearch.barHeight + 24))
    }
}
