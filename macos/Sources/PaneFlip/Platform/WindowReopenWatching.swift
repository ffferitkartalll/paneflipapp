import CoreGraphics

/// Tells of a window that was closed without being destroyed (its app only took it off the screen) and now comes back.
protocol WindowReopenWatching: AnyObject {
    var onReopen: ((CGWindowID) -> Void)? { get set }
    /// A window was made, ordered in or out, or destroyed.
    var onOrder: ((CGWindowID) -> Void)? { get set }
}
