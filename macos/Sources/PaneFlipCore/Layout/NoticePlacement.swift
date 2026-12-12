import CoreGraphics

/// Where the notice of a change stands on a display (Cocoa coordinates, origin at the bottom left).
public enum NoticePlacement {
    /// The notice stands in the middle of `area` (the display less the menu bar and the Dock), its foot twice the layout's margin at the screen's edges above the Dock
    /// (above the foot of `area`), and never wider than `area`.
    public static func frame(size: CGSize, in area: CGRect, margin: CGFloat) -> CGRect {
        let width = min(size.width, area.width)
        return CGRect(x: area.midX - width / 2, y: area.minY + 2 * margin, width: width, height: size.height)
    }

    /// `frame` moved straight down until it is wholly below the foot of `screen`: where the notice comes from and goes to.
    public static func belowScreen(_ frame: CGRect, of screen: CGRect) -> CGRect {
        frame.offsetBy(dx: 0, dy: screen.minY - frame.maxY)
    }
}
