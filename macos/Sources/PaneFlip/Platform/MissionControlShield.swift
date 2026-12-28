import AppKit

/// The window the system keeps over a whole display while a Mission Control is open (the system's, the zone's or the layout's) or App Exposé: the window manager's, or the Dock's on
/// macOS 26, where the Dock itself draws Mission Control. Its name is not used:
/// other apps' window names are only readable with the Screen Recording permission. The size check keeps the window manager's smaller windows (Stage Manager's strip, for one)
/// from counting.
enum MissionControlShield {
    /// Whether the Dock of this macOS draws Mission Control (26), not the window manager.
    static let isDocks: Bool = { if #available(macOS 27, *) { false } else { true } }()

    static func matches(_ window: [String: Any], displays: [CGSize], isDocks: Bool = isDocks) -> Bool {
        guard (window[kCGWindowOwnerName as String] as? String) == (isDocks ? "Dock" : "WindowManager"),
              (window[kCGWindowLayer as String] as? Int) == (isDocks ? 18 : 19),
              let bounds = window[kCGWindowBounds as String] as? [String: CGFloat],
              let w = bounds["Width"], let h = bounds["Height"] else { return false }
        return displays.contains { $0.width == w && $0.height == h }
    }
}
