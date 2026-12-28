/// macOS's tiling of a window dragged with Option held ("Hold ⌥ key while dragging windows to tile" in System Settings, on by default): it takes the
/// window over when the snap trigger has Option in it.
protocol OptionTilingControlling {
    /// Switches it off, or back to what the user set.
    func set(blocked: Bool)
}
