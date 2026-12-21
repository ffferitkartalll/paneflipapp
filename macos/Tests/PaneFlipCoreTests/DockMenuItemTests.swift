import Testing
import PaneFlipCore

struct DockMenuItemTests {
    @Test func textHasOneLinePerItemAndIndentsASubmenu() {
        let items = [DockMenuItem(title: "Settings", code: -2),
                     DockMenuItem(title: "Scene", code: 0, submenu: [DockMenuItem(title: "A", code: -100, marked: true)]),
                     .separator,
                     DockMenuItem(title: "Quit", code: -4)]

        #expect(DockMenuItem.text(items) == "-2\tSettings\n>0\tScene\n *-100\tA\n-\n-4\tQuit\n")
    }
}
