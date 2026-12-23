import PaneFlipCore

/// What happens at the keys of a zone's Mission Control.
enum PlacementEvent: Equatable {
    /// A key of the choice, while one is being made.
    case key(PlacementKey)
}
