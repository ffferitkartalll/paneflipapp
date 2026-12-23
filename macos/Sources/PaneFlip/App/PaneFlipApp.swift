import AppKit
import SwiftUI

struct PaneFlipApp: App {
    @NSApplicationDelegateAdaptor(AppReopenDelegate.self) private var reopen
    private let container = AppContainer()

    init() {
        // Start once the app has finished launching; nothing needs to be opened by the user first.
        let container = container
        NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main) { _ in
            container.start()
        }
    }

    var body: some Scene {
        // Opened from the PaneFlip button of the Dock, or the app's Settings item.
        Settings {
            if container.settingsNavigation.isUnlocked {
                SettingsView(repository: container.layoutRepository, layouts: container.layouts, scenes: container.scenes, sceneManager: container.sceneService, editor: container.editor, apps: container.layoutApps,
                             screens: container.screens,
                             settings: container.settings, launchAtLogin: container.launchAtLogin, relauncher: container.relauncher, catalog: container.appCatalog, updates: container.updates,
                             settingsPresence: container.dockGroups.settings(open:), navigation: container.settingsNavigation)
            }
        }
    }
}
