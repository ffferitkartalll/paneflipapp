import AppKit
import ApplicationServices

/// Undocumented but long-stable: maps an accessibility window to its CGWindowID.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

final class AXWindowSystem: WindowSystem {
    private let screens: ScreenProviding

    init(screens: ScreenProviding) {
        self.screens = screens
        // Every call here runs on the main thread. Without a limit, a hung app would block it for ~6 seconds.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
    }

    var isTrusted: Bool { AXIsProcessTrusted() }

    // MARK: Finding windows

    func focusedWindow() -> WindowRef? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier),
                                            kAXFocusedWindowAttribute as CFString, &v) == .success,
              let win = v else { return nil }
        return makeRef(win as! AXUIElement, pid: app.processIdentifier)
    }

    func windowUnderPointer() -> (ref: WindowRef, frame: CGRect)? {
        let p = screens.pointerAX
        var el: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &el) == .success,
              let el else { return nil }
        var v: CFTypeRef?
        var win = el
        if AXUIElementCopyAttributeValue(el, kAXWindowAttribute as CFString, &v) == .success, let w = v { win = w as! AXUIElement }
        var pid: pid_t = 0
        guard AXUIElementGetPid(win, &pid) == .success, pid != ProcessInfo.processInfo.processIdentifier,
              let ref = makeRef(win, pid: pid), let f = frame(win) else { return nil }
        return (ref, f)
    }

    func windows(ofApp pid: pid_t) -> [WindowRef] {
        // Asking this app about itself runs AppKit's accessibility in-process, which must stay on the main thread (this is called off it).
        guard pid != getpid() else { return [] }
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &v) == .success,
              let list = v as? [AXUIElement] else { return [] }
        return list.compactMap { el in
            var subrole: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXSubroleAttribute as CFString, &subrole) == .success,
                  (subrole as? String) == "AXStandardWindow", !minimized(el) else { return nil }
            return makeRef(el, pid: pid)
        }
    }

    // MARK: Reading and moving

    func frame(of ref: WindowRef) -> CGRect? { frame(ref.element) }

    func setFrame(_ rect: CGRect, of ref: WindowRef) {
        var p = rect.origin, s = rect.size
        // Size → position → size: the first size lets a window near a screen edge move, the last corrects what the move changed.
        if let sv = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(ref.element, kAXSizeAttribute as CFString, sv) }
        if let pv = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(ref.element, kAXPositionAttribute as CFString, pv) }
        if let sv = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(ref.element, kAXSizeAttribute as CFString, sv) }
        // Some apps ignore a shrink of a window that already reaches below the usable area (seen after the Dock moved
        // between displays). Asking for a smaller size first makes them take the wanted one. One retry, no more.
        guard let now = frame(ref.element), now.width - s.width > 1 || now.height - s.height > 1 else { return }
        var smaller = CGSize(width: max(s.width - 40, 1), height: max(s.height - 40, 1))
        if let sv = AXValueCreate(.cgSize, &smaller) { AXUIElementSetAttributeValue(ref.element, kAXSizeAttribute as CFString, sv) }
        if let sv = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(ref.element, kAXSizeAttribute as CFString, sv) }
    }

    func setPosition(_ point: CGPoint, of ref: WindowRef) {
        var p = point
        if let pv = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(ref.element, kAXPositionAttribute as CFString, pv) }
    }

    func title(of ref: WindowRef) -> String? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ref.element, kAXTitleAttribute as CFString, &v) == .success,
              let s = v as? String, !s.isEmpty else { return nil }
        return s
    }

    func isMinimized(_ ref: WindowRef) -> Bool { minimized(ref.element) }

    func isMinimized(number: CGWindowID, ofApp pid: pid_t) -> Bool {
        guard pid != getpid() else { return false }
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &v) == .success,
              let list = v as? [AXUIElement] else { return false }
        return list.contains { el in
            var id: CGWindowID = 0
            return _AXUIElementGetWindow(el, &id) == .success && id == number && minimized(el)
        }
    }

    /// Where the window server is asked to bring a window forward when that is asked on the main thread: it does not answer until the app does, and an app that is
    /// slow to answer (a mail client bringing its window up) must not hold the main thread.
    private static let focusQueue = DispatchQueue(label: "PaneFlip.raise", qos: .userInteractive)

    func raise(_ ref: WindowRef) {
        // Only this window comes forward, as when it is clicked: the app's windows on other displays stay behind.
        if Thread.isMainThread {
            Self.focusQueue.async { self.raiseOnly(ref) }
        } else {
            raiseOnly(ref)
        }
    }

    /// The raise through Accessibility, after the window server has brought the window forward: an app that is slow to answer (a mail client) takes the whole
    /// limit of a quarter of a second for it, and the slide that waits for the window must not wait for that.
    private static let raiseQueue = DispatchQueue(label: "PaneFlip.axraise", qos: .utility, attributes: .concurrent)

    private func raiseOnly(_ ref: WindowRef) {
        if WindowFocus.focus(ref) {
            Self.raiseQueue.async { AXUIElementPerformAction(ref.element, kAXRaiseAction as CFString) }
            return
        }
        // The app comes forward first: coming forward, it puts its own last window in front again (the one on another display, when it has windows on
        // several), so a window made main before that would lose the focus to it.
        // Making the owning app frontmost through AX works while PaneFlip itself is not the active app; while it is (one of its own
        // windows is in front), the app is asked to take the focus instead.
        if NSRunningApplication.current.isActive { NSRunningApplication(processIdentifier: ref.pid)?.activate() }   // not NSApp: this runs off the main thread too
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(ref.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(ref.element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(ref.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(ref.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }

    /// Where the window's own buttons are pressed: an app that is slow to answer must not hold the main thread.
    private static let actionQueue = DispatchQueue(label: "PaneFlip.windowAction", qos: .userInitiated, attributes: .concurrent)

    func close(_ ref: WindowRef) {
        Self.actionQueue.async {
            var button: CFTypeRef?
            guard AXUIElementCopyAttributeValue(ref.element, kAXCloseButtonAttribute as CFString, &button) == .success, let button else { return }
            AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
        }
    }

    func minimize(_ ref: WindowRef) {
        Self.actionQueue.async { AXUIElementSetAttributeValue(ref.element, kAXMinimizedAttribute as CFString, kCFBooleanTrue) }
    }

    // MARK: System window list

    func windowSets() -> (all: Set<CGWindowID>, onScreen: Set<CGWindowID>) {
        (Set(CGWindowNumbers.ids(.optionAll)), Set(CGWindowNumbers.ids(.optionOnScreenOnly)))
    }

    func isShowingWindow(ofApp pid: pid_t) -> Bool {
        windowList(.optionOnScreenOnly).contains { info in
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
            return (bounds["Width"] ?? 0) > 40 && (bounds["Height"] ?? 0) > 40
        }
    }

    /// The system lists windows front to back.
    func windowIDsFrontToBack() -> [CGWindowID] { CGWindowNumbers.ids(.optionOnScreenOnly) }

    private func windowList(_ option: CGWindowListOption) -> [[String: Any]] {
        CGWindowListCopyWindowInfo([option], kCGNullWindowID) as? [[String: Any]] ?? []
    }

    // MARK: Helpers

    private func makeRef(_ el: AXUIElement, pid: pid_t) -> WindowRef? {
        var id: CGWindowID = 0
        guard _AXUIElementGetWindow(el, &id) == .success, id != 0 else { return nil }
        return WindowRef(id: id, pid: pid, element: el)
    }

    private func minimized(_ el: AXUIElement) -> Bool {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, kAXMinimizedAttribute as CFString, &v) == .success && (v as? Bool) == true
    }

    private func frame(_ el: AXUIElement) -> CGRect? {
        var pv: CFTypeRef?, sv: CFTypeRef?
        var p = CGPoint.zero, s = CGSize.zero
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &pv) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sv) == .success,
              AXValueGetValue(pv as! AXValue, .cgPoint, &p),
              AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }
}
