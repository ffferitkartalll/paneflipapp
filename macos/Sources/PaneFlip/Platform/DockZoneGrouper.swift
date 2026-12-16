import Foundation
import notify
import PaneFlipCore

/// Tells the Dock payload the zone groups, as `DockZoneExposer` tells it the zone: a file next to the owner file and a notification. The payload works only for the owner.
final class DockZoneGrouper: DockZoneGrouping {
    private let file: URL
    /// What was told last: the payload is told only when it changes.
    private var told: String?

    var onDrop: ((DockZoneDrop) -> Void)?
    private var token: Int32 = 0

    init(folder: URL) {
        file = folder.appendingPathComponent("groups")
        let dropFile = folder.appendingPathComponent("drop")
        notify_register_dispatch("dev.paneflip.dockPayload.drop", &token, .main) { [weak self] _ in
            guard let drop = (try? String(contentsOf: dropFile, encoding: .utf8)).flatMap(DockZoneDrop.init(text:)) else { return }
            self?.onDrop?(drop)
        }
    }

    deinit { notify_cancel(token) }

    func arrange(_ entries: [DockZoneEntry]) {
        let text = DockZoneGroups.text(entries)
        guard text != told, (try? text.write(to: file, atomically: true, encoding: .utf8)) != nil else { return }
        told = text
        rearrange()
    }

    func rearrange() { notify_post("dev.paneflip.dockPayload.groups") }
}
