import AppKit
import Observation
import PaneFlipCore

/// The live state of one zone: which windows are stacked in it and which of them is in front.
/// Observable, so what shows it redraws itself when it changes.
@Observable
final class ZoneStack {

    let id: UUID
    var tabs: [Tab] = []
    var activeID: CGWindowID? {
        didSet { if let id = activeID { mru.removeAll { $0 == id }; mru.insert(id, at: 0) } }
    }

    /// Windows of this zone, most recently active first.
    @ObservationIgnored var mru: [CGWindowID] = []
    @ObservationIgnored var refs: [CGWindowID: WindowRef] = [:]
    /// Zone rectangle in top-left-origin (Accessibility) coordinates.
    @ObservationIgnored var rect: CGRect = .zero
    /// Where the windows of this zone stand: `rect`, or a waiting place at a display's edge while the zone is scrolled
    /// out of sight.
    @ObservationIgnored var frame: CGRect = .zero
    @ObservationIgnored var isParked = false
    /// Where the windows behind the front one wait (`PlannedZone.waiting(left:)`, the same place for both sides); nil: with the front one.
    @ObservationIgnored var waitingLeft: CGRect?
    @ObservationIgnored var waitingRight: CGRect?
    /// The side of the display the waiting place is at (`PlannedZone.waitingSide`).
    @ObservationIgnored var waitingSide: Parking.Side?
    /// The number the zone shows in its layout.
    @ObservationIgnored var number = 0
    /// Its place among all the zones of the strip, from the outermost on the left to the outermost on the right.
    @ObservationIgnored var order = 0

    init(id: UUID) { self.id = id }

    var isEmpty: Bool { tabs.isEmpty }

    /// Whether window `id` lies left of the front one in the zone's order.
    func liesLeftOfFront(_ id: CGWindowID) -> Bool {
        guard let at = tabs.firstIndex(where: { $0.id == id }), let front = tabs.firstIndex(where: { $0.id == activeID }) else { return false }
        return at < front
    }

    func refreshNames() {
        let names = TabNaming.displayNames(for: tabs.map { .init(appName: $0.appName, title: $0.title) })
        for (i, name) in names.enumerated() where tabs[i].displayName != name { tabs[i].displayName = name }
    }
}
