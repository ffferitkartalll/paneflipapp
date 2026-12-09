import Foundation

/// The cards of a zone's windows as the island's row has them, so the launchers show the same apps.
protocol ZoneCardSource: AnyObject {
    /// Every card of the zone's row: its windows and the apps of the zone that are not open.
    func allCards(of zone: UUID) -> [IslandWindow]
}
