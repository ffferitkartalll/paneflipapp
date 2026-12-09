import CoreGraphics
import Foundation

/// What the wheel and the fingers lead of the Mission Control of the whole layout: a swipe up opens it and one down closes it.
protocol LayoutGridLeading: AnyObject {
    /// A turn of the wheel; false while the layout's grid is not open.
    func turn(_ step: Int) -> Bool
    /// The fingers went `up` points (negative: down).
    func moveLead(by up: CGFloat, at time: TimeInterval)
    /// True when the system's own gesture opens it, following the fingers: their moves are then left to it.
    func armLead() -> Bool
    /// The fingers lifted.
    func endLead()
    /// Two fingers going sideways while it is open: false while it is not.
    func beginScrub() -> Bool
    func scrub(by delta: CGFloat, at time: TimeInterval)
    func endScrub()
}
