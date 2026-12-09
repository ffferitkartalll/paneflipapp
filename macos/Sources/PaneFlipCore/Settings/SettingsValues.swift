import Foundation

/// The persisted shape of the settings.
public struct SettingsValues: Equatable {
    /// Master switch: place apps into zones at all (snapping, remembering, restoring, the island).
    public var placementEnabled = true
    /// Use the app as an island at the middle of the menu bar. Off: the island is out of sight until a click on the menu bar icon opens it under the icon.
    public var islandEnabled = false
    /// Space between zones in points; not applied to screen edges.
    public var gap = 20.0
    /// A window dragged out of its zone goes back to the size it had before the zone took it in.
    public var restoreSizeOnLeave = true
    /// Space between the zones and the edges of the screen, in points.
    public var edgeMargin = 20.0
    /// Smallest width/height a zone may have, in points.
    public var minZoneSize = 240.0
    /// Look up brand icons for apps on the network (the names of the stacked apps are sent to the icon host).
    public var fetchBrandIcons = true
    /// Held while dragging a window to highlight zones and snap into one.
    public var snapTrigger = SnapTrigger.windowSnap
    /// Held over a zone with a click of the wheel button, or two fingers up and down, to open and close the zone's Mission Control.
    public var windowScrollKeys = SnapTrigger.windowScroll
    /// What the trackpad opens a zone's windows and moves to the zones beyond the screen with.
    public var trackpadMethod = TrackpadMethod.keysAndTwoFingers
    /// How far the content goes for the same stroke of the fingers (two with the keys held, or three and four), as a multiplier of the system's own
    /// trackpad speed.
    public var trackpadSpeed = 2.0
    /// Held while scrolling over the screen, with the mouse wheel or two fingers, to slide to the zones beyond its edges.
    public var stripScrollKeys = SnapTrigger.stripScroll

    /// Scroll toward the zones beyond the right or left edge of the screen under the pointer.
    public var scrollRightShortcut = SnapTrigger.scrollRight
    public var scrollLeftShortcut = SnapTrigger.scrollLeft
    /// Undo the last action on a window (added to a zone, taken out of one).
    public var undoWindowShortcut = SnapTrigger.undoWindow
    /// Enlarge the focused window of a zone for a while.
    public var enlargeWindowShortcut = SnapTrigger.enlargeWindow
    /// Open the grid of the windows of the zone in focus.
    public var zoneWindowsShortcut = SnapTrigger.zoneWindows
    /// Open the Mission Control of the whole layout of every display.
    public var layoutGridShortcut = SnapTrigger.layoutGrid
    /// Close the message of the island that offers the undo.
    public var closeWindowUndoNoticeShortcut = SnapTrigger.closeWindowUndoNotice

    /// The Caps Lock key is a modifier key of the app's shortcuts; the lock itself is Command and Caps Lock together.
    public var capsLockAsModifier = false

    /// The shortcuts that move the focus to the zone beside the one in focus work at all.
    public var zoneNavigationEnabled = true
    /// Move the focus to the zone above, to the left, below or to the right of the zone of the focused window.
    public var zoneUpShortcut = SnapTrigger.zoneUp
    public var zoneLeftShortcut = SnapTrigger.zoneLeft
    public var zoneDownShortcut = SnapTrigger.zoneDown
    public var zoneRightShortcut = SnapTrigger.zoneRight

    /// Send the focused window to a zone through the island: the arrow keys choose the zone, Return puts the window there.
    public var sendToZoneKeys = SnapTrigger.sendToZone

    /// Pressed twice quickly: turns the editing of the zone edges on (and off).
    public var zoneEdgeEditKeys = SnapTrigger.zoneEdgeEdit

    /// Where the displays stand on the desk; the zone moves between displays follow it.
    public var deskArrangement = DeskArrangement()

    /// Scrolling between the screens of a layout also comes to rest at the lines between zones, not only at the screens.
    public var scrollStopsAtZones = false
    /// Bundle identifiers of apps whose windows PaneFlip leaves alone.
    public var ignoredApps: [String] = []

    /// The language of the app: `systemLanguage` or a language code the string catalog has been translated into.
    public var language = SettingsValues.systemLanguage

    public static let systemLanguage = "system"

    public init() {}
}
