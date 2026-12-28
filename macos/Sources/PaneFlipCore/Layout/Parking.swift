import CoreGraphics

/// Where a window stands that belongs to a zone outside the screen: macOS lets a window rest with a single pixel on a
/// display and the rest beyond its left or right edge, so the window is out of sight unless another display lies there.
public enum Parking {

    /// The sides of `display` with no other display beside them (in the same band of height): a parked window reaches over
    /// nothing there. All frames in the same coordinates.
    public static func sides(of display: CGRect, others: [CGRect]) -> Sides {
        func beside(_ other: CGRect) -> Bool { other.minY < display.maxY && other.maxY > display.minY }
        return Sides(left: !others.contains { beside($0) && $0.maxX <= display.minX + 1 },
                     right: !others.contains { beside($0) && $0.minX >= display.maxX - 1 })
    }

    /// The side a window of `zone` waits at: the one the zone lies toward (left of the display's middle: the left), else the other free one. Nil when neither is free.
    public static func side(of zone: CGRect, on display: CGRect, sides: Sides) -> Side? {
        sides.side(toward: zone.midX < display.midX ? .left : .right)
    }

    /// `zone` moved so one pixel of it stays on `display`, at `side`; its size and height stay.
    public static func frame(for zone: CGRect, on display: CGRect, side: Side) -> CGRect {
        let x = side == .right ? display.maxX - 1 : display.minX - zone.width + 1
        return CGRect(x: x, y: zone.minY, width: zone.width, height: zone.height)
    }

    /// Where a window `width` wide stands at the waiting place `place`: an app may keep a width of its own, and the window still has to have one pixel on the
    /// display (at the left its right edge stays where the place's is).
    public static func origin(at place: CGRect, side: Side, width: CGFloat) -> CGPoint {
        CGPoint(x: side == .left ? place.maxX - width : place.minX, y: place.minY)
    }

    /// Where the front window of `zone` stands while the layout is `shift` points to the right of where `zone` lies: where the zone is while any of it is in view, else
    /// at its waiting place on the side it went out at (`side(of:on:sides:)`), so that a window never stands out of view on a side that has another display.
    public static func frame(for zone: CGRect, shiftedBy shift: CGFloat, on display: CGRect, sides: Sides) -> CGRect {
        let moved = zone.offsetBy(dx: shift, dy: 0)
        guard moved.maxX > display.minX + 1, moved.minX < display.maxX - 1 else {
            return side(of: moved, on: display, sides: sides).map { frame(for: zone, on: display, side: $0) } ?? moved
        }
        return moved
    }

    /// `zone` held where a window can really stand: at least one pixel of it stays on `display`, because macOS does not let
    /// a window rest entirely beyond a display's left or right edge.
    public static func standing(_ zone: CGRect, on display: CGRect) -> CGRect {
        var result = zone
        result.origin.x = min(max(zone.minX, display.minX - zone.width + 1), display.maxX - 1)
        return result
    }
}
