/// The system's Mission Control gesture (three fingers up), turned on for the zone's Mission Control to follow the fingers while System Settings
/// keeps showing it off; WindowManager lets it through only for a readied zone (`PaneFlipWindowManagerLoader`).
protocol MissionControlGestureControlling: AnyObject {
    /// Turns it on (until it is turned off or the app quits) or back to what the user set; true when it is on.
    func set(on: Bool) -> Bool
}
