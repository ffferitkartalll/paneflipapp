import CoreGraphics

/// A window of a zone, or an app of that zone that shows none (it is not open): what the launchers and the layout's search list.
struct IslandWindow: Equatable {
    /// The window; nil for an app that is not open.
    let windowID: CGWindowID?
    let bundleID: String
    let name: String
}
