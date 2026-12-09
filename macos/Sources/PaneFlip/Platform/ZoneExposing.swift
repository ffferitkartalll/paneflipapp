import CoreGraphics

/// Mission Control for one zone, or for every zone of the layouts at once: only their windows, laid out inside their zones.
protocol ZoneExposing: AnyObject {
    /// Opens it over `rect` (global, top-left origin) with `windows`; every other window on screen is out of view until it closes.
    func expose(rect: CGRect, windows: [CGWindowID])
    /// Opens it on every display with the windows of every one of `zones` (global, top-left origin), each laid out inside its own.
    /// `frames`: where windows stand that moved since it opened.
    func expose(zones: [(rect: CGRect, windows: [CGWindowID])], frames: [CGWindowID: CGRect])
    /// Closes the zone's Mission Control while it is on screen.
    func close()
    /// Readies it over `rect` with `windows` for the system's gesture (nil: none), which opens it following the fingers when it begins with the
    /// pointer on the zone. Nothing is kept out before the gesture begins.
    func prepare(rect: CGRect?, windows: [CGWindowID])
    /// The same for every zone of the layouts at once, wherever the pointer is.
    func prepare(zones: [(rect: CGRect, windows: [CGWindowID])])
    /// Whether the system's gesture may only open a readied zone's Mission Control; else it is the system's own, as without the app.
    func gesture(zoneOnly: Bool)
    /// Whether a finger touches the trackpad: nothing is given back while the fingers of a gesture may still go on.
    func fingers(down: Bool)
    /// Whether a zone is held now (its Mission Control open, on its way, or gone a moment ago): any Mission Control is then that zone's.
    var isHeld: Bool { get }
    /// Called on the main thread when a zone was taken or given back (`isHeld`), and when a request was answered without one.
    var onHeldChanged: (() -> Void)? { get set }
}
