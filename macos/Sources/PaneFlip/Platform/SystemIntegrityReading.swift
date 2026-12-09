import PaneFlipCore

/// The state of the Mac's System Integrity Protection.
protocol SystemIntegrityReading {
    /// What the protection allows now, or nil when the system does not say (the app then does not start).
    func read() -> SystemIntegrity?
    /// The arguments the system was started with, or nil when it does not say.
    func bootArguments() -> String?
}
