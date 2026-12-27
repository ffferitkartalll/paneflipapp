/// One app icon of a zone's group in the Dock.
public struct DockZoneEntry: Equatable {
    /// The display the zone is on (its UUID): that display's Dock shows the icon.
    public let display: String
    /// The zone's place, counted from 1 over all zones in order: tells one group from the next.
    public let zone: Int
    /// The number the layout shows in the zone (1, -1, +2): what the group's head says.
    public let label: String
    public let bundleID: String
    /// The app has a window in an earlier zone of the display too, so its own tile stands there and this icon is a copy of it.
    public let isCopy: Bool
    /// The zone hides its apps that are not running.
    public let hidesClosed: Bool

    public init(display: String, zone: Int, label: String, bundleID: String, isCopy: Bool, hidesClosed: Bool = false) {
        self.display = display
        self.zone = zone
        self.label = label
        self.bundleID = bundleID
        self.isCopy = isCopy
        self.hidesClosed = hidesClosed
    }
}
