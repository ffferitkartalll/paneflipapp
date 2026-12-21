import Foundation

/// The order of two process start times, the Dock's and this app's, which tells a Dock the app is about to replace from the one it restarted:
/// a Dock that began before the app is the old one (only slid away, never arranged, nothing waited for in it); one that began after it is the
/// app's own (the preload may be loading the payload, which is waited for). The Dock's launch date was unknown once (read as 0 s old) and the
/// old Dock was taken for the new one, so the kernel's start times are what is compared.
struct DockStartOrder: Equatable {
    /// Seconds since the epoch; nil (or 0) when the process's start is unknown.
    let dock: TimeInterval?
    let app: TimeInterval?

    /// Whether the Dock began before the app; nil when either start is unknown, and each caller keeps its own answer for that
    /// (the payload falls back to the Dock's age; loading the payload into an unknown Dock is not waited for).
    var dockBeganBeforeApp: Bool? {
        guard let dock, let app, dock > 0, app > 0 else { return nil }
        return dock < app
    }
}
