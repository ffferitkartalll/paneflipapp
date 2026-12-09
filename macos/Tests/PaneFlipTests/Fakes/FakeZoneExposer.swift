import CoreGraphics

/// The Dock's side of the zone's Mission Control: counts what is asked, keeps what was readied, and holds a zone when a test says so.
final class FakeZoneExposer: ZoneExposing {
    private(set) var requests = 0
    private(set) var prepared: (rect: CGRect?, windows: [CGWindowID])?
    private(set) var closes = 0
    private(set) var zoneOnly: Bool?
    var isHeld = false
    var onHeldChanged: (() -> Void)?

    func expose(rect: CGRect, windows: [CGWindowID]) { requests += 1 }
    private(set) var layout: [(rect: CGRect, windows: [CGWindowID])] = []
    private(set) var frames: [CGWindowID: CGRect] = [:]
    func expose(zones: [(rect: CGRect, windows: [CGWindowID])], frames: [CGWindowID: CGRect]) { (layout, self.frames) = (zones, frames) }
    func close() { closes += 1 }
    var readiedZones = 0
    func prepare(zones: [(rect: CGRect, windows: [CGWindowID])]) { readiedZones = zones.count }
    func prepare(rect: CGRect?, windows: [CGWindowID]) { prepared = (rect, windows) }
    func fingers(down: Bool) {}
    func gesture(zoneOnly: Bool) { self.zoneOnly = zoneOnly }
}
