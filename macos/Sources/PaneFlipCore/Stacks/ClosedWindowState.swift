/// Why a window left the screen, told by the window server's tags for it: an app that hides its window on close leaves neither mark below, so such a
/// window comes back as a new one would. A minimized window, or one of a hidden app, comes back where it was.
public enum ClosedWindowState {
    private static let minimized: UInt64 = 1 << 60
    private static let appHidden: UInt64 = 1 << 39

    /// A window with no tags is gone altogether.
    public static func isClosed(orderedIn: Bool, tags: UInt64) -> Bool {
        !orderedIn && tags != 0 && tags & (minimized | appHidden) == 0
    }
}
