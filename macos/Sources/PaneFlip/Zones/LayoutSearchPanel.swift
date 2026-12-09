import AppKit
import SwiftUI

/// The panel of the search bar, over Mission Control. It is key, so the field has a caret and takes clicks; the keys come from the event tap
/// (Mission Control keeps them from every window).
final class LayoutSearchPanel: LayoutSearchShowing {
    private var panel: Window?
    private let place = LayoutSearchPlace()
    private let islandShape: (ScreenInfo) -> CGRect?
    /// On its way out.
    private var leaving: Window?
    private lazy var driver = AppearDriver { [place] in place.appear = $0 }

    init(islandShape: @escaping (ScreenInfo) -> CGRect?) { self.islandShape = islandShape }

    func show(_ search: LayoutGridSearch, on screen: ScreenInfo, top: CGFloat) {
        panel?.orderOut(nil)
        leaving?.orderOut(nil)
        // Room round the bar for its shadow.
        let display = screen.cocoaFrame, width = LayoutGridSearchBar.width + 80, height = top + LayoutGridSearch.barHeight + 40
        let frame = CGRect(x: screen.axVisible.midX - width / 2, y: display.maxY - height, width: width, height: height)
        driver.reset()
        place.top = top
        place.notched = screen.notchWidth > 0
        place.islandCover = islandShape(screen).map { CGRect(x: $0.minX - frame.minX, y: frame.maxY - $0.maxY, width: $0.width, height: $0.height) }
        let panel = Window(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar   // the grid's own
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.contentView = NSHostingView(rootView: LayoutSearchView(search: search, place: place))
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(nil)   // no caret until a key or a click
        self.panel = panel
    }

    func arrive() { driver.slide(to: 1) }

    func follow(_ progress: CGFloat) {
        guard panel != nil else { return }
        driver.follow(to: progress)
    }

    func hide() {
        guard let panel else { return }
        self.panel = nil
        leaving = panel
        driver.slide(to: 0) { panel.orderOut(nil) }
    }

    private var field: NSTextView? { panel?.firstResponder as? NSTextView }
    var isEditing: Bool { field != nil }
    var isComposing: Bool { field?.hasMarkedText() == true }

    func edit(_ event: NSEvent) {
        guard let field else { return }
        guard event.modifierFlags.contains(.command) else { return field.keyDown(with: event) }
        // A menu-bar app has no Edit menu to give the field these.
        switch event.charactersIgnoringModifiers {
        case "a": field.selectAll(nil)
        case "c": field.copy(nil)
        case "v": field.paste(nil)
        case "x": field.cut(nil)
        case "z": field.undoManager?.undo()
        default: field.keyDown(with: event)
        }
    }

    func blur() { panel?.makeFirstResponder(nil) }
}
