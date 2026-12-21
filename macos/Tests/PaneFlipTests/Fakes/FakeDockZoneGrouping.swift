import PaneFlipCore

final class FakeDockZoneGrouping: DockZoneGrouping {
    var onDrop: ((DockZoneDrop) -> Void)?
    var onOpen: ((Int) -> Void)?
    private(set) var told: [[DockZoneEntry]] = []
    private(set) var settingsTold: [Bool] = []
    private(set) var rearranged = 0
    func arrange(_ entries: [DockZoneEntry]) { told.append(entries) }
    func settings(open: Bool) { settingsTold.append(open) }
    func rearrange() { rearranged += 1 }
}
