import CoreGraphics
import Observation

/// Where the search bar stands in its panel, and how far it has come down into it.
@Observable
final class LayoutSearchPlace {
    /// Told after the value is in place: a view that works it out at once would else read the old one.
    @ObservationIgnored private var kept: CGFloat = 0
    var appear: CGFloat {
        get { access(keyPath: \.appear); return kept }
        set { kept = newValue; withMutation(keyPath: \.appear) {} }
    }
    /// The bar's top, from the top of the panel (which begins at the top of the display).
    var top: CGFloat = 0
    /// Where the island stands, in the panel: the bar comes down from behind it.
    var islandCover: CGRect?
    /// The display has a real notch: the bar is black as the island there is.
    var notched = false
}
