import CoreGraphics
import Foundation
import PaneFlipCore

/// The cards of a zone's windows: its open windows, and the apps of it that are not open, in the memory's order.
final class ZoneWindowCards: ZoneCardSource {
    private let coordinator: StackCoordinator
    private let memory: StackMemory
    private let apps: AppCatalog

    init(coordinator: StackCoordinator, memory: StackMemory, apps: AppCatalog) {
        self.coordinator = coordinator
        self.memory = memory
        self.apps = apps
    }

    func allCards(of zone: UUID) -> [ZoneCard] {
        guard let stack = coordinator.stacks[zone] else { return [] }
        let tabs = Dictionary(stack.tabs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let openApps = Set(stack.tabs.map(\.bundleID))
        var cards: [ZoneCard] = [], shown = Set<CGWindowID>(), closed = Set<String>()
        func card(_ tab: ZoneStack.Tab) -> ZoneCard { ZoneCard(windowID: tab.id, bundleID: tab.bundleID, name: tab.displayName.isEmpty ? tab.appName : tab.displayName) }
        for slot in memory.slots(inZone: zone) {
            if let id = slot.windowID, let tab = tabs[id] {
                cards.append(card(tab))
                shown.insert(id)
            } else if !openApps.contains(slot.bundleID), closed.insert(slot.bundleID).inserted {
                cards.append(ZoneCard(windowID: nil, bundleID: slot.bundleID, name: apps.name(bundleID: slot.bundleID) ?? slot.bundleID))
            }
        }
        return cards + stack.tabs.filter { !shown.contains($0.id) }.map(card)   // a window the memory does not know yet stands last
    }
}
