import Foundation
import notify
import PaneFlipCore

/// Tells the Dock payload the zone groups, as `DockZoneExposer` tells it the zone: a file next to the owner file and a notification. The payload works only for the owner.
final class DockZoneGrouper: DockZoneGrouping {
    private let file: URL
    /// What was told last: the payload is told only when it changes.
    private var told: String?

    var onDrop: ((DockZoneDrop) -> Void)?
    var onOpen: ((Int) -> Void)?
    private var token: Int32 = 0
    private var openToken: Int32 = 0

    init(folder: URL) {
        file = folder.appendingPathComponent("groups")
        // The names the Dock shows over a zone's number, over the line after the groups and under a zone's icon dragged out of it: the payload has no strings of its own.
        try? String(localized: "Show the open windows in this zone").write(to: folder.appendingPathComponent("label"), atomically: true, encoding: .utf8)
        try? String(localized: "Show open windows in all zones").write(to: folder.appendingPathComponent("label-all"), atomically: true, encoding: .utf8)
        try? String(localized: "Send back to its zone").write(to: folder.appendingPathComponent("label-back"), atomically: true, encoding: .utf8)
        // The names of the two buttons at the left end of a bar, the same words as the island's buttons.
        try? String(localized: "Settings").write(to: folder.appendingPathComponent("label-settings"), atomically: true, encoding: .utf8)
        try? String(localized: "Quit").write(to: folder.appendingPathComponent("label-quit"), atomically: true, encoding: .utf8)
        let dropFile = folder.appendingPathComponent("drop")
        notify_register_dispatch("dev.paneflip.dockPayload.drop", &token, .main) { [weak self] _ in
            guard let drop = (try? String(contentsOf: dropFile, encoding: .utf8)).flatMap(DockZoneDrop.init(text:)) else { return }
            self?.onDrop?(drop)
        }
        let openFile = folder.appendingPathComponent("open")
        notify_register_dispatch("dev.paneflip.dockPayload.open", &openToken, .main) { [weak self] _ in
            guard let place = (try? String(contentsOf: openFile, encoding: .utf8)).flatMap({ Int($0) }) else { return }
            self?.onOpen?(place)
        }
    }

    deinit {
        notify_cancel(token)
        notify_cancel(openToken)
    }

    func arrange(_ entries: [DockZoneEntry]) {
        let text = DockZoneGroups.text(entries)
        guard text != told, (try? text.write(to: file, atomically: true, encoding: .utf8)) != nil else { return }
        told = text
        rearrange()
    }

    func rearrange() { notify_post("dev.paneflip.dockPayload.groups") }
}
