import CoreGraphics
import Foundation
import PaneFlipCore

extension LayoutCardScroll {
    /// One display's cards on their way: the scroll `offset` they were taken at, and where the scroll is now.
    struct Motion {
        let screen: ScreenInfo
        let offset: CGFloat
        var shown: CGFloat
        var start: CGFloat
        var from: CGFloat
        var to: CGFloat
        var began: TimeInterval = 0
        var tickedAt: TimeInterval = 0
        var gesture: ScrubGesture?
        /// The rest a glide caught by the fingers was heading to.
        var heading: CGFloat?

        init(screen: ScreenInfo, offset: CGFloat) {
            self.screen = screen
            self.offset = offset
            shown = offset
            start = offset
            from = offset
            to = offset
        }

        mutating func aim(_ target: CGFloat, at time: TimeInterval) {
            from = shown
            to = target
            began = time
        }
    }
}
