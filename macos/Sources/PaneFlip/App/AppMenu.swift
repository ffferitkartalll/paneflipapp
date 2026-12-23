import Foundation
import PaneFlipCore

/// The app's menu, in the one list the Dock's PaneFlip button menu comes from: the words, the scene list and the codes.
enum AppMenu {
    static let editLayout = String(localized: "Edit Layout")
    static let scene = String(localized: "Scene")
    static let quit = String(localized: "Quit")

    /// The Dock button's menu: the same words and scenes, without Settings (the left click opens it) or a title row, with a line between the groups.
    static func dockItems(scenes: [DisplayScene], active: UUID) -> [DockMenuItem] {
        [
            sceneItem(scenes: scenes, active: active),
            .separator,
            DockMenuItem(title: editLayout, code: DockZoneGroups.editLayout),
            .separator,
            DockMenuItem(title: quit, code: DockZoneGroups.quit),
        ]
    }

    /// The scenes as a submenu, the one in use ticked; a scene's code is where it stands in the list.
    private static func sceneItem(scenes: [DisplayScene], active: UUID) -> DockMenuItem {
        DockMenuItem(title: scene, code: 0, submenu: scenes.enumerated().map { index, scene in
            DockMenuItem(title: scene.title(in: scenes), code: DockZoneGroups.scene - index, marked: scene.id == active)
        })
    }
}
