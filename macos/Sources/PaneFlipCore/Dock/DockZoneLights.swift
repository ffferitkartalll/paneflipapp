import CoreGraphics
import Foundation

/// The lights of the Dock's zone groups: a zone in view has a band (white in a dark Dock, black in a light one), the zone with the focus one in the app's accent over it, a zone out of view none.
/// Written to the Dock's folder for the payload, which has no accent of its own.
public struct DockZoneLights {
    /// The accent as the island lights the focused zone, for a dark and a light Dock (the Dock's look, not the system's).
    public let accentDark: (red: CGFloat, green: CGFloat, blue: CGFloat)
    public let accentLight: (red: CGFloat, green: CGFloat, blue: CGFloat)
    /// One for each zone, in the order the zones are numbered: the number the groups file gives it too. `visible`: the part of the zone in view, as fractions of its width (nil: out of view).
    /// `column`: zones that stand one above the other share their x-range, so they share a column; the part in view is a part of the column, which the Dock's groups of those zones share.
    public let zones: [(zone: Int, visible: ClosedRange<CGFloat>?, focused: Bool, column: Int)]
    /// How long the payload slides a band to its new span, in seconds: the island's glide time while the layout glides, shorter as it follows.
    public let move: TimeInterval

    public init(accentDark: (red: CGFloat, green: CGFloat, blue: CGFloat), accentLight: (red: CGFloat, green: CGFloat, blue: CGFloat),
                zones: [(zone: Int, visible: ClosedRange<CGFloat>?, focused: Bool, column: Int)], move: TimeInterval) {
        self.accentDark = accentDark
        self.accentLight = accentLight
        self.zones = zones
        self.move = move
    }

    /// The column of each rect, in the order given: following rects with the same x-range (zones one above the other) are one column.
    /// shortcut: a zone as wide as two columns is a column of its own; the Dock then shows its own group's part, not the columns'.
    public static func columns(of rects: [CGRect]) -> [Int] {
        var column = -1
        var last: CGRect?
        return rects.map { rect in
            if let last, abs(last.minX - rect.minX) < 0.5, abs(last.maxX - rect.maxX) < 0.5 {} else { column += 1 }
            last = rect
            return column
        }
    }

    /// The part of a zone that `screen` shows, as fractions of the zone's width; nil when less than `StripGeometry.visibleEnough` shows (the zone is not in view then).
    public static func span(of zone: CGRect, in screen: CGRect) -> ClosedRange<CGFloat>? {
        let shown = zone.intersection(screen)
        guard zone.width > 0, !shown.isNull, shown.width >= StripGeometry.visibleEnough else { return nil }
        return min(max((shown.minX - zone.minX) / zone.width, 0), 1)...min(max((shown.maxX - zone.minX) / zone.width, 0), 1)
    }

    /// The payload's file: "accent r g b r g b" (dark, then light), "move seconds", then "zone visible focused from to column" per zone (visible and focused 0 or 1; from and to the part in view).
    public var text: String {
        let lines = zones.map { "\($0.zone) \($0.visible == nil ? 0 : 1) \($0.focused ? 1 : 0) \(word($0.visible?.lowerBound ?? 0)) \(word($0.visible?.upperBound ?? 0)) \($0.column)\n" }
        let dark = accentDark, light = accentLight
        let accent = "accent \(word(dark.red)) \(word(dark.green)) \(word(dark.blue)) \(word(light.red)) \(word(light.green)) \(word(light.blue))\n"
        return accent + "move \(word(CGFloat(move)))\n" + lines.joined()
    }

    /// Four decimals at most, with a dot whatever the system's language (the payload reads it with `doubleValue`).
    private func word(_ value: CGFloat) -> String { String((value * 10000).rounded() / 10000) }
}
