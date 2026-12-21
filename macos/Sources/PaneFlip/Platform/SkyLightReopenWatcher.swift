import AppKit
import CoreGraphics
import Foundation
import PaneFlipCore

/// Hears the window server order windows in and out. It tells this only of windows asked for, so every window is asked for as it is made. Asked from
/// the app's own connection: in the Dock the request would take the place of the Dock's own.
final class SkyLightReopenWatcher: WindowReopenWatching {
    var onReopen: ((CGWindowID) -> Void)?
    var onOrder: ((CGWindowID) -> Void)?

    private typealias Handler = @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?, Int32) -> Void
    private typealias Register = @convention(c) (Handler, UInt32, UnsafeMutableRawPointer?) -> CGError
    private typealias Connection = @convention(c) () -> Int32
    private typealias Request = @convention(c) (Int32, UnsafePointer<CGWindowID>, Int32) -> CGError
    private typealias OrderedIn = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<DarwinBoolean>) -> CGError

    private enum Event { static let made: UInt32 = 1325, destroyed: UInt32 = 1326, orderedIn: UInt32 = 815, orderedOut: UInt32 = 816 }

    private var connection: Int32 = 0
    private var request: Request?
    private let windows: WindowSystem
    private var orderedIn: OrderedIn?
    private var watched: Set<CGWindowID> = []
    private var closed: Set<CGWindowID> = []

    /// One for the app's life: the window server keeps the pointer it is given.
    init(windows: WindowSystem) {
        self.windows = windows
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let register = dlsym(library, "SLSRegisterNotifyProc"), let main = dlsym(library, "SLSMainConnectionID"),
              let request = dlsym(library, "SLSRequestNotificationsForWindows"),
              let orderedIn = dlsym(library, "SLSWindowIsOrderedIn") else { return }
        connection = unsafeBitCast(main, to: Connection.self)()
        self.request = unsafeBitCast(request, to: Request.self)
        self.orderedIn = unsafeBitCast(orderedIn, to: OrderedIn.self)
        let handler: Handler = { event, data, length, context, _ in
            let offset = event == 1325 || event == 1326 ? 8 : 0   // the desktop's number stands first in these
            guard let data, let context, length >= offset + 4 else { return }
            let window = data.loadUnaligned(fromByteOffset: offset, as: CGWindowID.self)
            Unmanaged<SkyLightReopenWatcher>.fromOpaque(context).takeUnretainedValue().heard(event, window)
        }
        let context = Unmanaged.passRetained(self).toOpaque()
        for event in [Event.made, Event.destroyed, Event.orderedIn, Event.orderedOut] {
            _ = unsafeBitCast(register, to: Register.self)(handler, event, context)
        }
        let list = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
        for window in list where window[kCGWindowLayer as String] as? Int == 0 {
            guard let id = window[kCGWindowNumber as String] as? CGWindowID else { continue }
            watched.insert(id)
            if isClosed(id) { closed.insert(id) }
        }
        ask()
    }

    private func ask() {
        let list = Array(watched)
        _ = list.withUnsafeBufferPointer { $0.baseAddress.map { request?(connection, $0, Int32(list.count)) } }
    }

    private func isClosed(_ window: CGWindowID) -> Bool {
        var isIn: DarwinBoolean = false
        guard orderedIn?(connection, window, &isIn) == .success, !isIn.boolValue, let (pid, height) = Self.owner(of: window),
              ClosedWindowState.isWindow(height: height), let app = NSRunningApplication(processIdentifier: pid) else { return false }
        return ClosedWindowState.isClosed(orderedIn: false, appHidden: app.isHidden, minimized: windows.isMinimized(number: window, ofApp: pid))
    }

    /// The app and the height of a window that still exists (a destroyed one is not described).
    static func owner(of window: CGWindowID) -> (pid: pid_t, height: CGFloat)? {
        var id = UnsafeRawPointer(bitPattern: UInt(window))
        guard let list = CFArrayCreate(nil, &id, 1, nil).flatMap({ CGWindowListCreateDescriptionFromArray($0) as? [[String: Any]] }), let info = list.first,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t,
              let bounds = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return nil }
        return (pid, bounds.height)
    }

    private func heard(_ event: UInt32, _ window: CGWindowID) {
        // Also when made: a window ordered in right after that is in before it was asked for, and no order event comes for it.
        onOrder?(window)
        switch event {
        case Event.made:
            if watched.insert(window).inserted { ask() }
        case Event.destroyed:
            watched.remove(window)
            closed.remove(window)
        case Event.orderedIn:
            if closed.remove(window) != nil { onReopen?(window) }
        default:
            // Looked at a moment later: one ordered straight back in was never closed.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
                if isClosed(window) { closed.insert(window) }
            }
        }
    }
}
