import AppKit

/// The app is asked to open again while it runs (it is started once more): the Settings window comes up,
/// as it is the only thing the app has to show.
final class AppReopenDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        SettingsWindowOpener.open()
        return false
    }
}
