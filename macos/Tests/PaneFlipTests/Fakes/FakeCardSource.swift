import CoreGraphics
import Foundation

final class FakeCardSource: ZoneCardSource {
    var cards: [UUID: [ZoneCard]] = [:]
    func allCards(of zone: UUID) -> [ZoneCard] { cards[zone] ?? [] }
    func card(_ window: CGWindowID, _ name: String) -> ZoneCard {
        ZoneCard(windowID: window, bundleID: "app.\(window)", name: name)
    }
}
