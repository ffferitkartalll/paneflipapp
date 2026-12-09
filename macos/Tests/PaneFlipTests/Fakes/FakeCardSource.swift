import CoreGraphics
import Foundation

final class FakeCardSource: ZoneCardSource {
    var cards: [UUID: [IslandWindow]] = [:]
    func allCards(of zone: UUID) -> [IslandWindow] { cards[zone] ?? [] }
    func card(_ window: CGWindowID, _ name: String) -> IslandWindow {
        IslandWindow(windowID: window, bundleID: "app.\(window)", name: name)
    }
}
