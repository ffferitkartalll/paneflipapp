import Foundation
import CoreGraphics
import notify

/// The payload in the Dock holds the new windows: the places are written to the `arrivals` file next to the owner file, and the payload answers with the window it holds.
final class DockPayloadArrivals: ArrivalHolding {
    var onArrival: ((CGWindowID, pid_t) -> Void)?
    var onRestoring: ((CGWindowID) -> Void)?
    private let file: URL
    private var writtenMinimized: String?
    private var restoring: Int32 = 0
    private var written: String?
    private var writtenHidden: String?   // nil: a file an earlier run left is written over, even with nothing
    private var arrived: Int32 = 0
    private var released: Int32 = 0
    private var taken: Int32 = 0

    init(file: URL = DockPayloadService.defaultOwnerFile.deletingLastPathComponent().appendingPathComponent("arrivals")) {
        self.file = file
        notify_register_check("dev.paneflip.dockPayload.release", &released)
        notify_register_check("dev.paneflip.dockPayload.hold", &taken)
        notify_register_dispatch("dev.paneflip.dockPayload.restoring", &restoring, .main) { [weak self] token in
            var state: UInt64 = 0
            if notify_get_state(token, &state) == NOTIFY_STATUS_OK { self?.onRestoring?(CGWindowID(state)) }
        }
        // shortcut: windows made within one turn of the main queue share one state, so only the last is heard; the payload lets the others go. A file of them if that shows.
        notify_register_dispatch("dev.paneflip.dockPayload.arrived", &arrived, .main) { [weak self] token in
            var state: UInt64 = 0
            guard notify_get_state(token, &state) == NOTIFY_STATUS_OK, state != 0 else { return }
            self?.onArrival?(CGWindowID(state >> 32), pid_t(truncatingIfNeeded: state))
        }
    }

    deinit {
        notify_cancel(arrived)
        notify_cancel(released)
        notify_cancel(taken)
        notify_cancel(restoring)
    }

    func hold(_ places: [String: CGPoint]) {
        let text = places.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.x) \($0.value.y)\n" }.joined()
        guard text != written else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? text.write(to: file, atomically: true, encoding: .utf8)) != nil else { return }
        written = text
        notify_post("dev.paneflip.dockPayload.arrivals")
    }

    func holdHidden(_ places: [CGWindowID: CGPoint]) {
        let text = places.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.x) \($0.value.y)\n" }.joined()
        guard text != writtenHidden else { return }
        guard (try? text.write(to: file.deletingLastPathComponent().appendingPathComponent("hidden"), atomically: true, encoding: .utf8)) != nil else { return }
        writtenHidden = text
        notify_post("dev.paneflip.dockPayload.hidden")
    }

    func holdMinimized(_ windows: [CGWindowID]) {
        let text = windows.sorted().map { "\($0)\n" }.joined()
        guard text != writtenMinimized else { return }
        guard (try? text.write(to: file.deletingLastPathComponent().appendingPathComponent("minimized"), atomically: true, encoding: .utf8)) != nil else { return }
        writtenMinimized = text
        notify_post("dev.paneflip.dockPayload.minimized")
    }

    func restore() { notify_post("dev.paneflip.dockPayload.restore") }

    func take(_ window: CGWindowID) {
        notify_set_state(taken, UInt64(window))
        notify_post("dev.paneflip.dockPayload.hold")
    }

    func release(_ window: CGWindowID) {
        notify_set_state(released, UInt64(window))
        notify_post("dev.paneflip.dockPayload.release")
    }
}
