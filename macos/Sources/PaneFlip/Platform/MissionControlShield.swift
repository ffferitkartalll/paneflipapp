import AppKit

/// The window the window manager keeps over a whole display while a Mission Control is open (the system's, the zone's or the layout's) or App Exposé. Its name is not used:
/// other apps' window names are only readable with the Screen Recording permission. The size check keeps the window manager's smaller windows (Stage Manager's strip, for one)
/// from counting.
enum MissionControlShield {
    static func matches(_ window: [String: Any], displays: [CGSize]) -> Bool {
        guard (window[kCGWindowOwnerName as String] as? String) == "WindowManager",
              (window[kCGWindowLayer as String] as? Int) == 19,
              let bounds = window[kCGWindowBounds as String] as? [String: CGFloat],
              let w = bounds["Width"], let h = bounds["Height"] else { return false }
        return displays.contains { $0.width == w && $0.height == h }
    }
}
