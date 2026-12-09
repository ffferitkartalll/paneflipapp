import Foundation

/// What a swipe or a scroll moves, or what it opens.
enum ScrollSwitchTarget: Equatable {
    /// The layout of the screen, toward the zones beyond its edges.
    case strip
    /// The keys that aim at the zone under the pointer are held: only a swipe up or down does anything (`grid`).
    case zone
    /// The grid of the windows of the zone under the pointer, opened and closed by a swipe up and down (the moves are how far the fingers went up).
    case grid
    /// The Mission Control of the whole layout of every display, opened by a swipe up and closed by one down (with the keys that scroll toward the screens beyond the edges held).
    case layoutGrid
    /// Three fingers up or down on the trackpad: the system's Mission Control gesture, which opens the zone's own when it is readied (`ZoneWindowsLeading.armLead`).
    case zoneMissionControl
}
