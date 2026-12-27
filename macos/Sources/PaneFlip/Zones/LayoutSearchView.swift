import SwiftUI

/// The search bar in its panel, brought up from the panel's bottom edge (the Dock's, or the display's) as the layout opens.
struct LayoutSearchView: View {
    let search: LayoutGridSearch
    let place: LayoutSearchPlace

    var body: some View {
        LayoutGridSearchBar(search: search)
            .offset(y: (1 - place.appear) * (place.bottom + LayoutGridSearch.barHeight + 24) - place.bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea()
    }
}
