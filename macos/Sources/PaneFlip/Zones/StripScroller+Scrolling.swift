import CoreGraphics
import Foundation
import PaneFlipCore

extension StripScroller {
    struct Scrolling {
        let id: Int
        let screen: ScreenInfo
        let geometry: StripGeometry
        let side: Parking.Sides
        let start: CGFloat
        let held: [Held]
        /// The rest position the scroll is heading to.
        var target: CGFloat
        var phase = Phase.covering
        /// Where the pictures are now, between the start and the target.
        var shown: CGFloat
        var glideFrom: CGFloat = 0
        var glideTo: CGFloat = 0
        var glideBegan: TimeInterval = 0
        /// Two fingers lead this scroll: the pictures follow `gesture` until the fingers lift (`released`), then glide on to a rest position.
        var led = false
        var released = false
        var gesture = ScrubGesture()
        /// How far the fingers went before the photographs were on the stage (not counted by the gesture).
        var early: CGFloat = 0
        /// The layout offset the pictures on the stage stand for: where this scroll began, or, for one that took over from another while it
        /// landed, where that one began (the pictures were not laid out again).
        var origin: CGFloat = 0
        /// How far the pictures have moved from where they stand on the stage.
        var shift: CGFloat { origin - shown }
        /// Where the glide stands at `time` (the clock of `now`): eased out, at `glideTo` once `duration` is over.
        func glidePosition(at time: TimeInterval, over duration: TimeInterval) -> CGFloat {
            let progress = min(max((time - glideBegan) / duration, 0), 1)
            return glideFrom + (glideTo - glideFrom) * CGFloat(1 - pow(1 - progress, 3))
        }
        /// The pictures were on the stage when it landed: it can be taken over.
        var staged = false
        /// Fingers caught a glide on its way: the rest it was heading to, and where the pictures stood when they were caught.
        var heading: CGFloat?
        var caughtAt: CGFloat = 0
    }
}
