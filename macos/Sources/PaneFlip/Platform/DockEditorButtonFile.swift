import Foundation
import notify
import PaneFlipCore

/// Tells the Dock payload the editor's buttons, as `DockZoneGrouper` tells it the zones: a file next to the owner file and a notification. A click on one comes back as a code of `DockZoneGrouper.onOpen`.
final class DockEditorButtonFile: DockEditorButtonShowing {
    private let file: URL

    init(folder: URL) {
        file = folder.appendingPathComponent("editor")
        // One left by an earlier run would empty the Dock with no editor open.
        try? FileManager.default.removeItem(at: file)
    }

    func show(_ buttons: [DockEditorButton], on display: String) {
        try? DockEditorButton.text(buttons, display: display).write(to: file, atomically: true, encoding: .utf8)
        tell()
    }

    func clear() {
        try? FileManager.default.removeItem(at: file)
        tell()
    }

    private func tell() { notify_post("dev.paneflip.dockPayload.editor") }
}
