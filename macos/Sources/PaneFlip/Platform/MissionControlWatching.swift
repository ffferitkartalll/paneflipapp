/// Tells when a Mission Control opens or closes, the moment the window server makes or destroys its shield window (no looking from time to time).
protocol MissionControlWatching: AnyObject {
    /// True when one opened, false when it was gone.
    var onChange: ((Bool) -> Void)? { get set }
    var isOpen: Bool { get }
}
