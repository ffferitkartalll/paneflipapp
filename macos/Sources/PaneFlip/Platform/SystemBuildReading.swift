/// The build of the system processes PaneFlip changes.
protocol SystemBuildReading {
    /// Whether everything that depends on the build of macOS was made for the one that runs: the app works in full on it, or not at all.
    func isKnown() -> Bool
}
