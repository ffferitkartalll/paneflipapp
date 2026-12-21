import AppKit
import SwiftUI

/// Shows the permission screen in its own window. Closing it without continuing quits the app, since PaneFlip
/// cannot do anything without the permissions.
final class PermissionsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var finished = false

    func show(model: PermissionsModel, onContinue: @escaping () -> Void) {
        finished = false
        let view = PermissionsView(
            model: model,
            onContinue: { [weak self] in
                self?.finished = true
                self?.window?.close()
                onContinue()
            },
            onQuit: { NSApp.terminate(nil) })
        let w = NSWindow(contentViewController: NSHostingController(rootView: view))
        w.title = "PaneFlip"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        if !finished { NSApp.terminate(nil) }
    }
}
