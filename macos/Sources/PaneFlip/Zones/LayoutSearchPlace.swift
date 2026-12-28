import CoreGraphics
import Observation

/// Where the search bar stands in its panel, and how far it has come up into it.
@Observable
final class LayoutSearchPlace {
    /// Told after the value is in place: a view that works it out at once would else read the old one.
    @ObservationIgnored private var kept: CGFloat = 0
    var appear: CGFloat {
        get { access(keyPath: \.appear); return kept }
        set { kept = newValue; withMutation(keyPath: \.appear) {} }
    }
    /// The room under the bar in the panel, which ends at the display's edge.
    var bottom: CGFloat = 0
}
