/// Puts the payload in the Dock, and says whether Dock took it.
protocol DockPayloadInstalling {
    func install() -> Bool
    /// Puts the zone area into WindowManager (once the payload is in), and says whether all of it is there.
    func installZoneArea() -> Bool
    /// Whether the Dock that is running holds this build of the payload (a Dock keeps the first payload it loaded, so after an update it holds an old one).
    func isCurrentInDock() -> Bool
}
