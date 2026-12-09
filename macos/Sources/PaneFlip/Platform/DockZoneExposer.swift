import AppKit
import Foundation
import notify

/// Asks the Dock payload for the zone's Mission Control (opened at once, or readied for the system's gesture): the request (the zone, its windows, the app's colour) goes in a file next to the owner file, and a notification wakes the payload.
final class DockZoneExposer: ZoneExposing, WindowDimming {
    private let file: URL
    private let preparedFile: URL
    /// What was readied last: the payload is told only when it changes.
    private var prepared: String?
    private var heldToken: Int32 = 0
    private var fingersToken: Int32 = 0
    private var zoneOnlyToken: Int32 = 0
    private let dimFile: URL
    private var dimmed: [CGWindowID] = []
    var onHeldChanged: (() -> Void)?

    init(folder: URL) {
        file = folder.appendingPathComponent("zone")
        preparedFile = folder.appendingPathComponent("prepared")
        dimFile = folder.appendingPathComponent("dim")
        notify_register_dispatch("dev.paneflip.dockPayload.zoneHeld", &heldToken, .main) { [weak self] _ in self?.onHeldChanged?() }
        fingers(down: false)   // what an app before this one said last
        prepare(rect: nil, windows: [])   // nor its zone
    }

    deinit {
        notify_cancel(heldToken)
        if fingersToken != 0 { notify_cancel(fingersToken) }
        if zoneOnlyToken != 0 { notify_cancel(zoneOnlyToken) }
    }

    var isHeld: Bool {
        var state: UInt64 = 0
        return notify_get_state(heldToken, &state) == NOTIFY_STATUS_OK && state != 0
    }

    func expose(rect: CGRect, windows: [CGWindowID]) {
        guard write(Self.request(frames: Self.words(rect), windows: windows), to: file) else { return }
        notify_post("dev.paneflip.dockPayload.zone")
    }

    func expose(zones: [(rect: CGRect, windows: [CGWindowID])], frames moved: [CGWindowID: CGRect]) {
        let text = Self.request(zones: zones) + moved.map { "\($0.key) \(Self.words($0.value))" }.joined(separator: " ") + "\n"
        guard write(text, to: file) else { return }
        notify_post("dev.paneflip.dockPayload.zone")
    }

    func close() { notify_post("dev.paneflip.dockPayload.zoneClose") }

    func dim(_ windows: [CGWindowID]) {
        guard windows != dimmed, write(windows.map(String.init).joined(separator: " "), to: dimFile) else { return }
        dimmed = windows
        notify_post("dev.paneflip.dockPayload.dim")
    }

    func prepare(rect: CGRect?, windows: [CGWindowID]) {
        ready(rect.map { Self.request(frames: Self.words($0), windows: windows) } ?? "")
    }

    func prepare(zones: [(rect: CGRect, windows: [CGWindowID])]) { ready(Self.request(zones: zones) + "\n") }

    private func ready(_ text: String) {
        guard text != prepared, write(text, to: preparedFile) else { return }
        prepared = text
        notify_post("dev.paneflip.dockPayload.zonePrepare")
    }

    func gesture(zoneOnly: Bool) {
        if zoneOnlyToken == 0 { notify_register_check("dev.paneflip.zoneOnlyGesture", &zoneOnlyToken) }
        notify_set_state(zoneOnlyToken, zoneOnly ? 1 : 0)
        notify_post("dev.paneflip.zoneOnlyGesture")
    }

    func fingers(down: Bool) {
        if fingersToken == 0 { notify_register_check("dev.paneflip.fingers", &fingersToken) }
        notify_set_state(fingersToken, down ? 1 : 0)
        notify_post("dev.paneflip.fingers")
    }

    private static func words(_ rect: CGRect) -> String { "\(rect.minX) \(rect.minY) \(rect.width) \(rect.height)" }

    private static func request(zones: [(rect: CGRect, windows: [CGWindowID])]) -> String {
        let frames = "layout " + zones.map { words($0.rect) }.joined(separator: " ")
        // The windows go in the request's sorted order, then each one's zone in that order.
        let members = zones.enumerated().flatMap { zone in zone.element.windows.map { (window: $0, zone: zone.offset) } }.sorted { $0.window < $1.window }
        return request(frames: frames, windows: members.map(\.window)) + members.map { String($0.zone) }.joined(separator: " ") + "\n"
    }

    private static func request(frames: String, windows: [CGWindowID]) -> String {
        let accent = AppAccent.rgb(dark: NSApp.effectiveAppearance.isDark)   // the frame of the card under the pointer
        // Sorted: the payload keeps a zone held as it is when the same request comes again.
        return frames + "\n" + windows.sorted().map(String.init).joined(separator: " ") + "\n"
            + "\(accent.red) \(accent.green) \(accent.blue) 1\n"
    }

    private func write(_ text: String, to url: URL) -> Bool {
        (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil
    }
}
