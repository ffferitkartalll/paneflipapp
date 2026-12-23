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
        /// When the cards reached their end but are still held for the frame to be asked for; nil while moving.
        var restedAt: TimeInterval?
        /// The frame was asked for before the rest, and what waited was run.
        var asked = false
        /// A `letGo` is still owed for the asked frame.
        var awaited = false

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
            restedAt = nil
            asked = false
            awaited = false
        }
    }
}
