import PaneFlipCore

final class FakeDockZoneGrouping: DockZoneGrouping {
    var onDrop: ((DockZoneDrop) -> Void)?
    var onOpen: ((Int) -> Void)?
    var onZoneAction: ((DockZoneAction) -> Void)?
    private(set) var told: [[DockZoneEntry]] = []
    private(set) var menus: [[DockMenuItem]] = []
    private(set) var lightsTold: [DockZoneLights] = []
    private(set) var settingsTold: [Bool] = []
    private(set) var rearranged = 0
    func arrange(_ entries: [DockZoneEntry]) { told.append(entries) }
    func menu(_ items: [DockMenuItem]) { menus.append(items) }
    func lights(_ lights: DockZoneLights) { lightsTold.append(lights) }
    func settings(open: Bool) { settingsTold.append(open) }
    func rearrange() { rearranged += 1 }
}
