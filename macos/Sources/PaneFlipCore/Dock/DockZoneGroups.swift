/// The Dock's zone groups: the apps of each zone side by side, zone after zone. Each display has a Dock of its own, so an app in several zones of a display is in each group; its first group there has the
/// app's own tile, the others copies. Apps in no zone are not here: the payload leaves them after the groups, in the order the Dock has them.
public enum DockZoneGroups {
    /// `zones`: the apps of every zone (bundle identifiers, in the order of the zone's cards), the zones in the order they are numbered. An empty zone keeps its number and has one entry with `emptyZone` for an app, also when no zone has an app.
    public static let emptyZone = "-"

    /// What the payload tells the app for a click that is not a zone's number: the line after the groups, and the PaneFlip button at the left end of a bar
    /// (a left click opens Settings; a right click is the Dock's own tile menu, whose items are these codes).
    public static let allZones = -1, settings = -2, editLayout = -3, quit = -4
    /// A scene item's code: the scene at `index` of the list the app wrote is `scene - index`.
    public static let scene = -100
    public static func sceneIndex(_ code: Int) -> Int? { code <= scene ? scene - code : nil }

    /// A button of the layout editor in the Dock: the one at `index` of the editor's tools is `editorTool - index` (they end before the scenes begin).
    public static let editorTool = -20
    public static func editorToolIndex(_ code: Int) -> Int? { code <= editorTool && code > scene ? editorTool - code : nil }

    /// The click on the button of a zone's apps that are not running: the zone's place is the code less this.
    public static let closedApps = 100_000
    public static func closedAppsPlace(_ code: Int) -> Int? { code > closedApps ? code - closedApps : nil }

    /// `hiding`: the places of the zones that hide their apps that are not running.
    public static func entries(zones: [(display: String, label: String, apps: [String])], hiding: Set<Int> = []) -> [DockZoneEntry] {
        var seen: [String: Set<String>] = [:]
        var result: [DockZoneEntry] = []
        for (index, apps) in zones.enumerated() {
            let (display, label, apps) = apps
            if !apps.contains(where: { !$0.isEmpty }) {
                result.append(DockZoneEntry(display: display, zone: index + 1, label: label, bundleID: emptyZone, isCopy: false, hidesClosed: hiding.contains(index + 1)))
            }
            var inZone = Set<String>()
            for bundleID in apps where !bundleID.isEmpty && inZone.insert(bundleID).inserted {
                result.append(DockZoneEntry(display: display, zone: index + 1, label: label, bundleID: bundleID, isCopy: !seen[display, default: []].insert(bundleID).inserted, hidesClosed: hiding.contains(index + 1)))
            }
        }
        return result
    }

    /// The file the payload reads: one line per icon, "display zone copy hidden label bundleID" (copy and hidden, whether the zone hides its apps that are not running, are 0 or 1).
    public static func text(_ entries: [DockZoneEntry]) -> String {
        entries.map { "\($0.display) \($0.zone) \($0.isCopy ? 1 : 0) \($0.hidesClosed ? 1 : 0) \($0.label) \($0.bundleID)\n" }.joined()
    }
}
