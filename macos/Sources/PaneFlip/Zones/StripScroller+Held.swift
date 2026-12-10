import CoreGraphics
import Foundation
import PaneFlipCore

extension StripScroller {
    /// A window of the screen's zones, with where its zone stood when the scroll began.
    struct Held {
        let ref: WindowRef
        let zone: UUID
        let rect: CGRect
        let isFront: Bool
        let isParked: Bool
        /// Behind the front one, left of it in the zone's order: it waits at the left edge.
        let liesLeft: Bool
        /// It leaves the front of its zone while the layout scrolls, and another comes: where each of the two slides from or to.
        var slidesFrom: CGRect? = nil
        var slidesTo: CGRect? = nil
    }
}
