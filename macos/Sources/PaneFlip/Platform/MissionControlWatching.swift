/// Tells when a Mission Control or App Exposé opens or closes, the moment it does (no looking from time to time).
protocol MissionControlWatching: AnyObject {
    /// True when one opened, false when it was gone.
    var onChange: ((Bool) -> Void)? { get set }
    var isOpen: Bool { get }
}
