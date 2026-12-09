import AppKit

extension LayoutSearchPanel {
    /// A borderless panel does not take the keys by itself.
    final class Window: NSPanel {
        override var canBecomeKey: Bool { true }
    }
}
