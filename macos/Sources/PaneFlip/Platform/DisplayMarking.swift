import CoreGraphics

/// Two clear windows of the app's on every display, kept only while the layout's Mission Control is readied or open. WindowManager lays the cards of a
/// display out again only when the windows it shows there change: the Dock payload has the two change places in it, so no card has to go for it.
protocol DisplayMarking: AnyObject {
    /// Puts two on each display (their frames as AppKit has them); gives the windows in the same order.
    func mark(_ displays: [CGRect]) -> [[CGWindowID]]
    func clear()
}
