import CoreGraphics
import PaneFlipCore

/// A zone as laid out for the current scroll of its screen.
struct PlannedZone: Equatable {
    /// Where the zone stands, in top-left-origin (Accessibility) coordinates; outside the screen when it is scrolled away.
    let rect: CGRect
    /// Where its windows stand: the zone itself, or the place a window waits when the zone is out of sight.
    let frame: CGRect
    let isParked: Bool
    /// Where the windows behind the one in front wait: at the display's edge, one point of them on it (`Parking`), both at the edge nearest
    /// to the zone (the other edge when that one has a display beside it). Nil: they stand with the front one (a zone out of sight,
    /// or a screen with a display on each side).
    let waitingLeft: CGRect?
    let waitingRight: CGRect?
    /// The side of the display the zone's waiting place (`waitingLeft`, `waitingRight`, or `frame` when parked) is at; nil: it has none.
    let waitingSide: Parking.Side?
    /// The number the zone shows (its place in its layout); decides between zones that are equally near.
    let number: Int
    /// Its place in the order of all the zones of the strip, from the outermost on the left to the outermost on the right: the order the focus goes through the
    /// zones that lie side by side.
    let order: Int

    init(rect: CGRect, frame: CGRect? = nil, isParked: Bool = false, waitingLeft: CGRect? = nil, waitingRight: CGRect? = nil, waitingSide: Parking.Side? = nil, number: Int = 0, order: Int = 0) {
        self.number = number
        self.order = order
        self.rect = rect
        self.frame = frame ?? rect
        self.isParked = isParked
        self.waitingLeft = waitingLeft
        self.waitingRight = waitingRight
        self.waitingSide = waitingSide
    }

    /// Where a window behind the front one waits: on the left or on the right of it in the zone's order.
    func waiting(left: Bool) -> CGRect? { left ? waitingLeft : waitingRight }
}
