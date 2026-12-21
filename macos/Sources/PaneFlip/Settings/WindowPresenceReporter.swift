import AppKit
import SwiftUI

/// Reports when the window hosting this view is open, for the Dock's bars.
struct WindowPresenceReporter: NSViewRepresentable {
    /// Whether the window gets a minimize button (the Settings window of an app does not have one by default).
    var minimizable = false
    /// Given to the window, so that others can tell it.
    var identifier: NSUserInterfaceItemIdentifier?
    /// Told when the window opens or closes: the Dock's bars keep the PaneFlip button hovered while it is open.
    var onSettingsPresence: ((Bool) -> Void)?

    func makeNSView(context: Context) -> WindowPresenceView {
        let view = WindowPresenceView()
        view.onOpen = { [minimizable, identifier, onSettingsPresence] in
            if let identifier { $0.identifier = identifier }
            if minimizable { $0.styleMask.insert(.miniaturizable) }
            onSettingsPresence?(true)
        }
        view.onClose = { [onSettingsPresence] _ in onSettingsPresence?(false) }
        return view
    }

    func updateNSView(_ view: WindowPresenceView, context: Context) {}
}
