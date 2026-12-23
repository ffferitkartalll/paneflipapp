import AppKit

/// `DisplayMarking` with panels of one point that let the mouse through. At the normal level and on every desktop: WindowManager makes cards of such windows only.
final class ClearDisplayMarks: DisplayMarking {
    private var panels: [NSPanel] = []

    func mark(_ displays: [CGRect]) -> [[CGWindowID]] {
        while panels.count > displays.count * 2 { panels.removeLast().orderOut(nil) }
        while panels.count < displays.count * 2 { panels.append(Self.panel()) }
        return displays.enumerated().map { index, display in
            panels[index * 2 ..< index * 2 + 2].map { panel in
                panel.setFrame(CGRect(x: display.midX, y: display.midY, width: 1, height: 1), display: false)
                if !panel.isVisible { panel.orderBack(nil) }
                return CGWindowID(panel.windowNumber)
            }
        }
    }

    func clear() { panels.forEach { $0.orderOut(nil) } }

    private static func panel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .normal
        panel.collectionBehavior = [.managed, .canJoinAllSpaces, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.setAccessibilityElement(false)
        return panel
    }
}
