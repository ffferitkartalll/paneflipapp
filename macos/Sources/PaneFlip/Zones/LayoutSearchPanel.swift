import AppKit
import SwiftUI

/// The panel of the search bar, over Mission Control. It is key, so the field has a caret and takes clicks; the keys come from the event tap
/// (Mission Control keeps them from every window).
final class LayoutSearchPanel: LayoutSearchShowing {
    private var panel: Window?
    private let place = LayoutSearchPlace()
    /// On its way out.
    private var leaving: Window?
    private lazy var driver = AppearDriver { [place] in place.appear = $0 }

    func show(_ search: LayoutGridSearch, on screen: ScreenInfo, bottom: CGFloat) {
        panel?.orderOut(nil)
        leaving?.orderOut(nil)
        // It reaches down to the display's edge, under the Dock's windows: the bar comes up from there behind the Dock.
        let bottom = bottom + screen.cocoaVisibleFrame.minY - screen.cocoaFrame.minY
        // Room round the bar for its shadow.
        let width = LayoutGridSearch.barWidth + 80, height = bottom + LayoutGridSearch.barHeight + 40
        let frame = CGRect(x: screen.axVisible.midX - width / 2, y: screen.cocoaFrame.minY, width: width, height: height)
        driver.reset()
        place.bottom = bottom
        let panel = Window(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        // The Dock's level: over the shield of Mission Control, which is one below it.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.contentView = NSHostingView(rootView: LayoutSearchView(search: search, place: place))
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        if let dock = Self.lowestDockWindow() { panel.order(.below, relativeTo: dock) }   // the Dock and the names of its icons stay in front of the bar
        panel.makeKey()
        panel.makeFirstResponder(nil)   // no caret until a key or a click
        self.panel = panel
    }

    /// The Dock draws its names in its own windows. The list is front to back.
    private static func lowestDockWindow() -> Int? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.last {
            $0[kCGWindowOwnerName as String] as? String == "Dock" && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.dockWindow))
        }?[kCGWindowNumber as String] as? Int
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
