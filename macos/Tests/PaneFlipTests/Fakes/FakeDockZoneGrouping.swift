import PaneFlipCore

final class FakeDockZoneGrouping: DockZoneGrouping {
    var onDrop: ((DockZoneDrop) -> Void)?
    private(set) var told: [[DockZoneEntry]] = []
    private(set) var rearranged = 0
    func arrange(_ entries: [DockZoneEntry]) { told.append(entries) }
    func rearrange() { rearranged += 1 }
}
