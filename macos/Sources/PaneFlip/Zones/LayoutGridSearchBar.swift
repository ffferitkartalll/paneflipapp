import SwiftUI

/// The search bar of the layout's Mission Control, between the zones and the Dock: the system's search field and, at its right end, how many zones and windows there are, on the
/// system's glass. The keys typed go to it from `LayoutSearch`; a click on the field gives it the keys, a click on the rest does nothing but keep Mission Control open.
struct LayoutGridSearchBar: View {
    let search: LayoutGridSearch

    var body: some View {
        HStack(spacing: 10) {
            LayoutSearchField(search: search)
            HStack(spacing: 0) { Text("\(search.zones) zones"); Text(verbatim: " · "); Text("\(search.windows) windows") }
                .foregroundStyle(.secondary).monospacedDigit().lineLimit(1).fixedSize()
        }
        .padding(.leading, 6)
        .padding(.trailing, 16)
        .frame(width: LayoutGridSearch.barWidth, height: LayoutGridSearch.barHeight)
        .glassEffect()
        .contentShape(Capsule())
        .onTapGesture {}   // a click on the bar is not one on what is behind it
    }
}
