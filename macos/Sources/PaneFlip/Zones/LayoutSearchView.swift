import SwiftUI

/// The search bar in its panel: placed and brought down from the top.
struct LayoutSearchView: View {
    let search: LayoutGridSearch
    let place: LayoutSearchPlace

    var body: some View {
        LayoutGridSearchBar(search: search, themed: !place.notched)
            .transformEnvironment(\.colorScheme) { if place.notched { $0 = .dark } }
            .offset(y: place.top)
            .modifier(BarComesFromTop(place: place))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
    }
}
