import CoreGraphics
import Foundation
import PaneFlipCore

/// Works out which zones exist right now and where, for the scroll each screen is at. Pure calculation over the layouts,
/// the settings and the scroll.
struct ZonePlanner {
    let layouts: LayoutRepository
    let settings: AppSettings
    let viewport: StripViewport

    /// The gap between zones and the margin of a screen, as its layout has them.
    func spacing(for key: String) -> (gap: CGFloat, margin: CGFloat) {
        let layout = layouts.activeLayout(for: key)
        return (CGFloat(layout?.gap(in: settings.values) ?? settings.values.gap), CGFloat(layout?.edgeMargin(in: settings.values) ?? settings.values.edgeMargin))
    }

    /// Zones in view stand where they are; zones scrolled out of sight wait at a display's edge (see `Parking`). A screen
    /// with a display on each side has no such place, so the zones beyond its edges do not exist there.
    func plan(on screens: [ScreenInfo]) -> [UUID: PlannedZone] {
        var zones: [UUID: PlannedZone] = [:]
        for screen in screens {
            guard let (geometry, sides) = strip(of: screen, among: screens) else { continue }
            let display = screen.cocoaFrame
            let layout = layouts.activeLayout(for: screen.key)
            let offset = geometry.clamped(viewport.offset(for: screen.key))
            for zone in geometry.zones(offset: offset) {
                let number = layout?.strip.position(of: zone.id)?.number ?? 0
                let order = layout?.strip.zoneIDs.firstIndex(of: zone.id) ?? 0
                // Zones side by side would wait at the very same place: each zone's is a little lower, so a window's frame tells its zone (the layout's Mission Control).
                let lowered = zone.rect.offsetBy(dx: 0, dy: CGFloat(order * 4))
                // The side nearest to the zone, or the other one when a display lies there.
                let side = Parking.side(of: zone.rect, on: display, sides: sides)
                let waiting = side.map { Parking.frame(for: lowered, on: display, side: $0) }
                if zone.isOnScreen {
                    zones[zone.id] = PlannedZone(rect: zone.rect, waitingLeft: waiting, waitingRight: waiting, waitingSide: side, number: number, order: order)
                } else if let waiting {
                    zones[zone.id] = PlannedZone(rect: zone.rect, frame: waiting, isParked: true, waitingSide: side, number: number, order: order)
                }
            }
        }
        return zones
    }

    /// Where every zone stands when its screen of the strip is in view, whatever the scroll is now.
    func homes(on screens: [ScreenInfo]) -> [UUID: CGRect] {
        screens.reduce(into: [:]) { homes, screen in
            var screen = screen
            screen.axVisible = screen.axVisibleAfterQuit ?? screen.axVisible
            guard let (geometry, _) = strip(of: screen, among: screens) else { return }
            for zone in geometry.zones(offset: 0) { homes[zone.id] = geometry.rectInView(of: zone.id) }
        }
    }

    /// Where a zone will stand on `screen` once the layout has scrolled to `offset`: the same rectangle `plan` gives then.
    func rect(of zone: UUID, at offset: CGFloat, on screen: ScreenInfo, among screens: [ScreenInfo]) -> CGRect? {
        guard let (geometry, _) = strip(of: screen, among: screens) else { return nil }
        return geometry.zones(offset: offset).first { $0.id == zone }?.rect
    }

    /// The strip of a screen's active layout and the sides its out-of-sight windows wait at (none: nowhere, so the areas
    /// beyond its edges are left out).
    func strip(of screen: ScreenInfo, among screens: [ScreenInfo]) -> (StripGeometry, Parking.Sides)? {
        guard let layout = layouts.activeLayout(for: screen.key) else { return nil }
        let others = screens.filter { $0.displayID != screen.displayID }.map(\.cocoaFrame)
        let sides = Parking.sides(of: screen.cocoaFrame, others: others)
        return (StripGeometry(strip: sides.isEmpty ? StripLayout(root: layout.root) : layout.strip,
                                       screen: screen.axVisible, gap: spacing(for: screen.key).gap, margin: spacing(for: screen.key).margin,
                              stopsAtZones: settings.values.scrollStopsAtZones), sides)
    }
}
