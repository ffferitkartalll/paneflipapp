/// Which scroll events over a Dock move the layout with no key held. A swipe of fingers belongs, with its end and its glide, to what the pointer was on as it
/// began: one begun over a window that glides on as the pointer comes to a Dock stays the window's. Value type; pure.
public struct DockScroll {
    private var beganOverDock = false

    public init() {}

    /// `phase` is the event's scroll phase (1 began, 128 may begin, 0 for the glide). `overDock` is asked at each event of a wheel, and of fingers only as they begin.
    public mutating func takes(_ kind: WheelKind, phase: Int, overDock: () -> Bool) -> Bool {
        guard kind == .fingers else { return overDock() }
        if phase == 1 || phase == 128 { beganOverDock = overDock() }
        return beganOverDock
    }
}
