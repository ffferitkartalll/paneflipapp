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
    /// The zone items of an app's Dock menu: put the app in a zone, take it out of one, move it from one zone to another (the zones of both displays).
    private let add: (String, UUID) -> Void
    private let remove: (String, UUID, [UUID]) -> Void
    private let send: (String, UUID, UUID, [UUID]) -> Void
    private let open: (UUID) -> Void
    private let openAll: () -> Void
    /// Whether the zones hide their apps that are not running from the start, and the zones whose button has changed that since.
    private let startsHidingClosed: Bool
    private var changedClosed: Set<UUID> = []
    private let openSettings: () -> Void
    private let editLayout: () -> Void
    private let quit: () -> Void
    private let selectScene: (Int) -> Void
    private let pressEditorTool: (Int) -> Void
    /// The items of the PaneFlip button's right-click menu, from `AppMenu.dockItems`.
    private let menuItems: () -> [DockMenuItem]
    /// The zone with the focus, and the part of each zone in view on a display (its layout's own offset, or the one given): what the Dock's bands show.
    private let focusedZone: () -> UUID?
    private let zoneSpans: (String, CGFloat?) -> [UUID: ClosedRange<CGFloat>]
    /// The column of each zone of a display (zones one above the other share one): where they stand in the strip does not change with a scroll.
    private let zoneColumns: (String) -> [UUID: Int]
    /// The accent in a dark and a light Dock.
    private let accent: () -> (dark: (red: CGFloat, green: CGFloat, blue: CGFloat), light: (red: CGFloat, green: CGFloat, blue: CGFloat))
    /// Whether the zone in focus gets its band in the Dock (the Dock tab's switch); the zones in view keep theirs.
    private let focusedLights: () -> Bool
    /// What is in view: at the last full look, or where the last scroll step puts it (the layout takes a moment to stand there, and a look in that moment would send the bands back).
    private var steadySpans: [UUID: ClosedRange<CGFloat>] = [:]
    /// The last step of a scroll: looks within `scrollGrace` of it keep `steadySpans`.
    private var scrolledAt = Date.distantPast
    private let scrollGrace: TimeInterval = 1.5
    private var timer: Timer?
    /// The displays the Dock's bars were made for, and for how many looks others have been connected.
    private var barsFor: Set<String> = []
    private var looksChanged = 0

    /// `zones`: every zone of the layouts in use, in the order they are numbered.
    /// `place`: an icon was dropped: the drop, the zone it left, the zone it is in now and the zones of those two displays' layouts.
    /// `open`: a zone's number was clicked.
    /// `openAll`: the line after the groups was clicked.
    /// `startsHidingClosed`: whether the zones hide their apps that are not running until their button is clicked.
    /// `openSettings`: the PaneFlip button at the left end of a bar was clicked (it opens the settings window).
    /// `editLayout`, `quit`, `selectScene`: items of the button's right-click menu were chosen; `selectScene` by the scene's place in the list.
    /// `pressEditorTool`: a button of the layout editor in the Dock was clicked, by its place among the editor's tools.
    /// `menuItems`: what that menu shows, written to the Dock folder with the zones.
    /// `displays`: the displays connected. `restartDock`: a display's bar cannot be made or taken away in a running Dock, so other displays mean another Dock.
    init(memory: StackMemory, zones: @escaping () -> [(display: String, id: UUID, label: String)], grouping: DockZoneGrouping,
         displays: @escaping () -> Set<String>, restartDock: @escaping () -> Void,
         place: @escaping (DockZoneDrop, UUID, UUID, [UUID]) -> Void = { _, _, _, _ in },
         add: @escaping (String, UUID) -> Void = { _, _ in },
         remove: @escaping (String, UUID, [UUID]) -> Void = { _, _, _ in },
         send: @escaping (String, UUID, UUID, [UUID]) -> Void = { _, _, _, _ in },
         open: @escaping (UUID) -> Void = { _ in }, openAll: @escaping () -> Void = {},
         startsHidingClosed: Bool = false,
         openSettings: @escaping () -> Void = {}, editLayout: @escaping () -> Void = {}, quit: @escaping () -> Void = {},
         selectScene: @escaping (Int) -> Void = { _ in }, pressEditorTool: @escaping (Int) -> Void = { _ in }, menuItems: @escaping () -> [DockMenuItem] = { [] },
         focusedZone: @escaping () -> UUID? = { nil },
         zoneSpans: @escaping (String, CGFloat?) -> [UUID: ClosedRange<CGFloat>] = { _, _ in [:] },
         zoneColumns: @escaping (String) -> [UUID: Int] = { _ in [:] },
         accent: @escaping () -> (dark: (red: CGFloat, green: CGFloat, blue: CGFloat), light: (red: CGFloat, green: CGFloat, blue: CGFloat)) = {
             (dark: AppAccent.rgb(dark: true), light: AppAccent.rgb(dark: false))
         },
         focusedLights: @escaping () -> Bool = { true }) {
        self.focusedZone = focusedZone
        self.zoneSpans = zoneSpans
        self.zoneColumns = zoneColumns
        self.accent = accent
        self.focusedLights = focusedLights
        self.open = open
        self.openAll = openAll
        self.startsHidingClosed = startsHidingClosed
        self.openSettings = openSettings
        self.editLayout = editLayout
        self.quit = quit
        self.selectScene = selectScene
        self.pressEditorTool = pressEditorTool
        self.menuItems = menuItems
        self.place = place
        self.add = add
        self.remove = remove
        self.send = send
        self.displays = displays
        self.restartDock = restartDock
        self.memory = memory
        self.zones = zones
        self.grouping = grouping
        grouping.onDrop = { [weak self] in self?.dropped($0) }
        grouping.onOpen = { [weak self] in self?.opened($0) }
        grouping.onZoneAction = { [weak self] in self?.acted($0) }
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
        if let index = DockZoneGroups.editorToolIndex(place) { return pressEditorTool(index) }
        let zones = zones()
        if let closed = DockZoneGroups.closedAppsPlace(place) {
            guard zones.indices.contains(closed - 1) else { return }
            changedClosed.formSymmetricDifference([zones[closed - 1].id])
            return update()
        }
        guard zones.indices.contains(place - 1) else { return }
        open(zones[place - 1].id)
    }

    /// A zone is 0 for the Dock's tiles without a zone: an icon dragged out of a zone leaves it (Remove From Zone), one dragged from there onto a zone is added to it (Add To Zone),
    /// as the app's zone menu items do; between zones (or within one) it is placed where it was let go.
    private func dropped(_ drop: DockZoneDrop) {
        let zones = zones()
        func zone(_ place: Int) -> (display: String, id: UUID, label: String)? { zones.indices.contains(place - 1) ? zones[place - 1] : nil }
        if drop.from == 0 {
            guard let to = zone(drop.to) else { return }
            add(drop.bundleID, to.id)
            // The gap shown during the drag: after the app it stands after (none: first), as a move within the zone does.
            place(drop, to.id, to.id, zones.map(\.id))
        } else if drop.to == 0 {
            guard let from = zone(drop.from), from.display == drop.display else { return }
            remove(drop.bundleID, from.id, zones.map(\.id))
        } else {
            guard let from = zone(drop.from), from.display == drop.display, let to = zone(drop.to) else { return }
            place(drop, from.id, to.id, zones.filter { $0.display == from.display || $0.display == to.display }.map(\.id))
        }
        update()
    }

    /// A zone item of an app's Dock menu: the zones are the same list the menu was made from (every layout in use, in the order they are numbered).
    private func acted(_ action: DockZoneAction) {
        let zones = zones()
        guard zones.indices.contains(action.zone - 1) else { return }
        let from = zones[action.zone - 1]
        switch action.kind {
        case .add:
            add(action.bundleID, from.id)
        case .remove:
            remove(action.bundleID, from.id, zones.map(\.id))
        case .send:
            guard zones.indices.contains(action.target - 1) else { return }
            let to = zones[action.target - 1]
            send(action.bundleID, from.id, to.id, zones.filter { $0.display == from.display || $0.display == to.display }.map(\.id))
        }
        update()
    }

    func start() {
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.update()
            self?.checkDisplays()
        }
        // The Dock puts a new app's tile last and drops a closed one's after a moment, and on a display with another resolution it has room for more or fewer icons: the groups are put right again then.
        let workspace = NSWorkspace.shared.notificationCenter
        for (center, name) in [(workspace, NSWorkspace.didLaunchApplicationNotification), (workspace, NSWorkspace.didTerminateApplicationNotification),
                               (.default, NSApplication.didChangeScreenParametersNotification)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.grouping.rearrange() }
            }
        }
    }

    func zonesDidChange() { update() }

    /// The focus moved: the bands of the Dock's groups change now, not at the next second.
    func lightsDidChange() { lights(zones()) }

    /// A display's layout glides to or follows `offset`: the bands get the part of each zone in view there, written when it changes (the edges of the grey band move as the layout does).
    /// `glide`: the clock's 0.3 s glide, so the band takes the scroll's curve; else the fingers, whose steps the payload only smooths.
    func followScroll(display: String, offset: CGFloat, glide: Bool = false) {
        scrolledAt = Date()
        lights(zones(), at: offset, on: display, move: glide ? 0.3 : 0.06)
    }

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
        grouping.arrange(DockZoneGroups.entries(zones: zones.map { zone in (zone.display, zone.label, apps.filter { $0.zoneID == zone.id }.map(\.bundleID)) },
                                               hiding: Set(zones.indices.filter { changedClosed.contains(zones[$0].id) != startsHidingClosed }.map { $0 + 1 })))
        grouping.menu(menuItems())
        lights(zones)
    }

    /// `offset` on `display`: that display's zones are where its layout stands at that offset, the other displays as they are.
    private func lights(_ zones: [(display: String, id: UUID, label: String)], at offset: CGFloat? = nil, on display: String? = nil, move: TimeInterval = 0.15) {
        var spans: [UUID: ClosedRange<CGFloat>]
        if let offset, let display {
            spans = steadySpans
            for zone in zones where zone.display == display { spans[zone.id] = nil }
            spans.merge(zoneSpans(display, offset)) { $1 }
            steadySpans = spans
        } else if Date().timeIntervalSince(scrolledAt) < scrollGrace {
            spans = steadySpans
        } else {
            spans = [:]
            for display in Set(zones.map(\.display)) { spans.merge(zoneSpans(display, nil)) { $1 } }
            steadySpans = spans
        }
        let focused = focusedZone(), colour = accent(), showsFocus = focusedLights()
        // A column's number is its display's own plus the display's place, so that two displays' columns are never one.
        var columns: [UUID: Int] = [:]
        for (place, display) in Set(zones.map(\.display)).sorted().enumerated() { columns.merge(zoneColumns(display).mapValues { place * 10_000 + $0 }) { $1 } }
        grouping.lights(DockZoneLights(accentDark: colour.dark, accentLight: colour.light,
                                       zones: zones.enumerated().map { (zone: $0.offset + 1, visible: spans[$0.element.id], focused: showsFocus && focused == $0.element.id, column: columns[$0.element.id] ?? -($0.offset + 1)) },
                                       move: move))
    }
}
