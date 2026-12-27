import CoreGraphics

/// The usable area of a display once the Dock's strip is taken away.
enum DockArea {
    /// Whether the Dock stands on `display`: its middle does. One as long as its edge reaches a few points over the display beside it.
    static func stands(_ dock: CGRect, on display: CGRect) -> Bool { display.contains(CGPoint(x: dock.midX, y: dock.midY)) }

    /// `area` without the strip the Dock takes along the edge of `display` it stands at (all in top-left-origin
    /// coordinates). Nothing changes when the Dock is on another display or the system already left room for it.
    /// The edge is the one the Dock is set to (`orientation`, nil: the bottom): a full Dock comes as near to the two edges beside it as a Dock that stands there.
    static func excluding(_ dock: CGRect?, from area: CGRect, orientation: String?, onDisplay display: CGRect, slack: CGFloat = 8) -> CGRect {
        guard let dock, stands(dock, on: display) else { return area }
        // The tray stands a few points inside the strip the system reserves: only a real overlap counts (`slack`; none for the whole strip, `reserved`).
        let edge: CGFloat = 40
        var usable = area
        switch orientation {
        case "left":
            guard abs(dock.minX - display.minX) < edge, dock.maxX > usable.minX + slack else { break }
            usable.size.width -= dock.maxX - usable.minX
            usable.origin.x = dock.maxX
        case "right":
            guard abs(dock.maxX - display.maxX) < edge, dock.minX < usable.maxX - slack else { break }
            usable.size.width = dock.minX - usable.minX
        default:
            guard abs(dock.maxY - display.maxY) < edge, dock.minY < usable.maxY - slack else { break }
            usable.size.height = dock.minY - usable.minY
        }
        return usable
    }

    /// The strip to keep free for the Dock when the system keeps `inset` free now and `last` was kept before, for icons of the same size. A Dock with no more room along its edge
    /// makes its icons smaller and stands lower: the zones, and the windows in them, stay as they were.
    static func strip(inset: CGFloat, last: CGFloat?, dock: CGRect, orientation: String?, onDisplay display: CGRect) -> CGFloat {
        guard let last, last > inset else { return inset }
        let upright = orientation == "left" || orientation == "right"
        let length = upright ? dock.height : dock.width, thickness = upright ? dock.width : dock.height
        // The Dock keeps two tiles' room to the display's ends when it makes its icons smaller.
        return length + 2 * thickness >= (upright ? display.height : display.width) ? last : inset
    }

    /// The Dock's tray widened to the whole strip the system keeps free along its edge (the tray stands a few points inside the strip, or outside it).
    /// All in top-left-origin coordinates; `orientation` is the Dock's setting (nil: the bottom).
    static func reserved(_ dock: CGRect, strip: CGFloat, orientation: String?, onDisplay display: CGRect) -> CGRect {
        var wide = dock
        switch orientation {
        case "left": wide.origin.x = display.minX; wide.size.width = strip
        case "right": wide.origin.x = display.maxX - strip; wide.size.width = strip
        default: wide.origin.y = display.maxY - strip; wide.size.height = strip
        }
        return wide
    }

    /// A one point stand-in for a Dock that is not on `display` at its edge, for `reserved` to widen.
    static func standIn(orientation: String?, onDisplay display: CGRect) -> CGRect {
        switch orientation {
        case "left": CGRect(x: display.minX, y: display.midY, width: 1, height: 1)
        case "right": CGRect(x: display.maxX - 1, y: display.midY, width: 1, height: 1)
        default: CGRect(x: display.midX, y: display.maxY - 1, width: 1, height: 1)
        }
    }
}
