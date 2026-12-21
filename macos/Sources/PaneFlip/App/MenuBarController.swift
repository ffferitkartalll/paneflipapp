import AppKit
import PaneFlipCore

/// The icon in the menu bar. A left click opens the island under the icon (not when the app is used as an island); a right click (or a click with Control held) opens the menu.
// shortcut: not checked by the compiler; every use is on the main thread (the status item and its clicks).
final class MenuBarController: @unchecked Sendable {
    private let settings: AppSettings
    private let menu: NSMenu
    private var item: NSStatusItem?
    /// A click on the icon, with the app not used as an island: opens the island under the icon.
    var onOpenIsland: (() -> Void)?

    /// Where the icon stands (screen coordinates).
    var iconFrame: CGRect? { item?.button?.window?.frame }

    init(settings: AppSettings, menu: NSMenu) {
        self.settings = settings
        self.menu = menu
    }

    func install() {
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.image = NSImage(named: "MenuBarIcon")
        self.item = item
    }

    @objc private func clicked() {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            // The menu is only attached for this click: with one attached the button would always open it.
            item?.menu = menu
            item?.button?.performClick(nil)
            item?.menu = nil
        } else if !settings.values.islandEnabled {
            onOpenIsland?()
        }
    }
}
