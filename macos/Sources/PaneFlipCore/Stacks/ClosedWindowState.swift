import CoreGraphics

/// Why a window left the screen, from facts any app may read (no Screen Recording): an app that hides its window on close leaves it neither minimized nor with
/// its app hidden, so such a window comes back as a new one would. A minimized window, or one of a hidden app, comes back where it was.
public enum ClosedWindowState {
    /// A window the app took off the screen without destroying it. A window that is gone is not listed at all.
    public static func isClosed(orderedIn: Bool, appHidden: Bool, minimized: Bool) -> Bool {
        !orderedIn && !appHidden && !minimized
    }

    /// A window of the app, not one of the strips apps keep for their toolbars (these also count for no Dock icon's dot).
    public static func isWindow(height: CGFloat) -> Bool { height > 100 }
}
