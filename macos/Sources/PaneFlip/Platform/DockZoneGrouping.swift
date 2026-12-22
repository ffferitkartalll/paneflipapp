import PaneFlipCore

/// Where the Dock's zone groups are told to: the apps of each zone side by side in the Dock, the zone's number at the head of its group.
protocol DockZoneGrouping: AnyObject {
    /// The icons the Dock shows in groups, zone after zone; nothing: the Dock as it is.
    /// An app's icon was dropped in the Dock's groups.
    var onDrop: ((DockZoneDrop) -> Void)? { get set }
    /// An item of an app's Dock menu (Add To Zone, Remove From Zone, Send To Another Zone) was chosen.
    var onZoneAction: ((DockZoneAction) -> Void)? { get set }
    /// A zone's number in the Dock was clicked; the zone by its place, counted from 1 over all zones; -1: the line after the groups was clicked, for all zones; -2: the PaneFlip button at the left end of a bar, which opens Settings (`DockZoneGroups`).
    var onOpen: ((Int) -> Void)? { get set }
    func arrange(_ entries: [DockZoneEntry])
    /// The items of the PaneFlip button's right-click menu: the Dock's own tile menu, filled with them.
    func menu(_ items: [DockMenuItem])
    /// Which zone groups are lit: in view, or focused.
    func lights(_ lights: DockZoneLights)
    /// The Settings window is open or closed: while it is open the Dock's bars keep the PaneFlip button hovered.
    func settings(open: Bool)
    /// An app came or went: the Dock has changed its own order, and the groups are put right again.
    func rearrange()
}
