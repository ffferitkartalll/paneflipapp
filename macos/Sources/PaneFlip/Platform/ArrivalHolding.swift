import CoreGraphics
import Foundation

/// New windows held at their zone's waiting place from the moment they are made, so none is seen where its app puts it.
protocol ArrivalHolding: AnyObject {
    /// A window of an app that has a zone was made and is held.
    var onArrival: ((CGWindowID, pid_t) -> Void)? { get set }
    /// Where a new window of each app (by bundle identifier) waits; none for an app that is not listed.
    func hold(_ places: [String: CGPoint])
    /// A window its app had closed without destroying is coming back: it is held as a new one is, if its app is listed.
    func take(_ window: CGWindowID)
    /// The windows of hidden apps to hold at these places until they are no longer listed.
    func holdHidden(_ places: [CGWindowID: CGPoint])
    /// A listed minimized window's tile was clicked in the Dock, which waits for `restore()`.
    var onRestoring: ((CGWindowID) -> Void)? { get set }
    /// The minimized windows whose return the Dock holds back.
    func holdMinimized(_ windows: [CGWindowID])
    /// The window held back may come now.
    func restore()
    /// The window is not slid in: it shows where it stands.
    func release(_ window: CGWindowID)
}
