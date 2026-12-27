import Foundation

/// The order of the Dock's start and the moment this app comes to put its payload in (its owner file is written then; its own start is earlier, and a Dock that an earlier
/// run's watcher restarts in between is still an old one), which tells a Dock the app is about to replace from the one it restarted:
/// a Dock that began before the app is the old one (only slid away, never arranged, nothing waited for in it); one that began after it is the
/// app's own (the preload may be loading the payload, which is waited for). The Dock's launch date was unknown once (read as 0 s old) and the
/// old Dock was taken for the new one, so the kernel's start time is what is compared.
struct DockStartOrder: Equatable {
    /// Seconds since the epoch; nil (or 0) when unknown.
    let dock: TimeInterval?
    let app: TimeInterval?

    /// Whether the Dock began before the app; nil when either start is unknown, and each caller keeps its own answer for that
    /// (the payload falls back to the Dock's age; loading the payload into an unknown Dock is not waited for).
    var dockBeganBeforeApp: Bool? {
        guard let dock, let app, dock > 0, app > 0 else { return nil }
        return dock < app
    }
}
