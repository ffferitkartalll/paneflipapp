import AppKit
import Foundation
import PaneFlipCore

/// Keeps the Dock's zone groups in step with the zones' apps: told when the zones change and once a second (an app joins a zone or leaves it without the zones changing);
/// the port is told only what differs.
final class DockZoneGroupsService: ZonePresenting {
    private let memory: StackMemory
    private let zones: () -> [(display: String, id: UUID, label: String)]
    private let grouping: DockZoneGrouping
    private let displays: () -> Set<String>
    private let restartDock: () -> Void
    private let place: (DockZoneDrop, UUID, UUID, [UUID]) -> Void
    private let open: (UUID) -> Void
    private let openAll: () -> Void
    private let openSettings: () -> Void
    private let editLayout: () -> Void
    private let quit: () -> Void
    private let selectScene: (Int) -> Void
    /// The items of the PaneFlip button's right-click menu, from the same list as the menu bar's.
    private let menuItems: () -> [DockMenuItem]
    private var timer: Timer?
    /// The displays the Dock's bars were made for, and for how many looks others have been connected.
    private var barsFor: Set<String> = []
    private var looksChanged = 0

    /// `zones`: every zone of the layouts in use, in the order they are numbered.
    /// `place`: an icon was dropped: the drop, the zone it left, the zone it is in now and the zones of those two displays' layouts.
    /// `open`: a zone's number was clicked.
    /// `openAll`: the line after the groups was clicked.
    /// `openSettings`: the PaneFlip button at the left end of a bar was clicked (it opens the settings window).
    /// `editLayout`, `quit`, `selectScene`: items of the button's right-click menu were chosen; `selectScene` by the scene's place in the list.
    /// `menuItems`: what that menu shows, written to the Dock folder with the zones.
    /// `displays`: the displays connected. `restartDock`: a display's bar cannot be made or taken away in a running Dock, so other displays mean another Dock.
    init(memory: StackMemory, zones: @escaping () -> [(display: String, id: UUID, label: String)], grouping: DockZoneGrouping,
         displays: @escaping () -> Set<String>, restartDock: @escaping () -> Void,
         place: @escaping (DockZoneDrop, UUID, UUID, [UUID]) -> Void = { _, _, _, _ in },
         open: @escaping (UUID) -> Void = { _ in }, openAll: @escaping () -> Void = {},
         openSettings: @escaping () -> Void = {}, editLayout: @escaping () -> Void = {}, quit: @escaping () -> Void = {},
         selectScene: @escaping (Int) -> Void = { _ in }, menuItems: @escaping () -> [DockMenuItem] = { [] }) {
        self.open = open
        self.openAll = openAll
        self.openSettings = openSettings
        self.editLayout = editLayout
        self.quit = quit
        self.selectScene = selectScene
        self.menuItems = menuItems
        self.place = place
        self.displays = displays
        self.restartDock = restartDock
        self.memory = memory
        self.zones = zones
        self.grouping = grouping
        grouping.onDrop = { [weak self] in self?.dropped($0) }
        grouping.onOpen = { [weak self] in self?.opened($0) }
    }

    private func opened(_ place: Int) {
        switch place {
        case DockZoneGroups.allZones: return openAll()
        case DockZoneGroups.settings: return openSettings()
        case DockZoneGroups.editLayout: return editLayout()
        case DockZoneGroups.quit: return quit()
        default: break
        }
        if let index = DockZoneGroups.sceneIndex(place) { return selectScene(index) }
        let zones = zones()
        guard zones.indices.contains(place - 1) else { return }
        open(zones[place - 1].id)
    }

    private func dropped(_ drop: DockZoneDrop) {
        let zones = zones()
        func zone(_ place: Int) -> (display: String, id: UUID, label: String)? { zones.indices.contains(place - 1) ? zones[place - 1] : nil }
        guard let from = zone(drop.from), from.display == drop.display, let to = zone(drop.to) else { return }
        place(drop, from.id, to.id, zones.filter { $0.display == from.display || $0.display == to.display }.map(\.id))
        update()
    }

    func start() {
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.update()
            self?.checkDisplays()
        }
        // The Dock puts a new app's tile last and drops a closed one's after a moment: the groups are put right again then.
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.grouping.rearrange() }
            }
        }
    }

    func zonesDidChange() { update() }

    /// The Settings window opened or closed: the Dock's bars keep the PaneFlip button hovered while it is open.
    func settings(open: Bool) { grouping.settings(open: open) }

    /// Once a second: other displays than the bars were made for, the same for three looks (a display comes and goes while the Mac wakes), restart the Dock.
    func checkDisplays() {
        let now = displays()
        guard !now.isEmpty, now != barsFor else { looksChanged = 0; return }
        if barsFor.isEmpty { barsFor = now; return }
        looksChanged += 1
        guard looksChanged >= 3 else { return }
        barsFor = now
        looksChanged = 0
        restartDock()
    }

    private func update() {
        let zones = zones()
        let apps = memory.apps(inZones: zones.map(\.id))
        grouping.arrange(DockZoneGroups.entries(zones: zones.map { zone in (zone.display, zone.label, apps.filter { $0.zoneID == zone.id }.map(\.bundleID)) }))
        grouping.menu(menuItems())
    }
}
