import AppKit
import PaneFlipCore
import SwiftUI

/// The menu bar menu: the app's name, the scene switcher and layout actions, Settings and Quit, each group set apart by a divider.
struct MenuContent: View {
    let scenes: SceneRepository
    let sceneManager: SceneManaging
    let editor: LayoutEditing
    let openSettings: () -> Void

    var body: some View {
        Button("PaneFlip") {}
            .disabled(true)
        Divider()
        MenuScenes(scenes: scenes, manager: sceneManager)
        Button(AppMenu.editLayout) { editor.toggleAtPointer() }
        Divider()
        Button(AppMenu.settings, action: openSettings)
            .keyboardShortcut(",")
        Divider()
        Button(AppMenu.quit) { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
