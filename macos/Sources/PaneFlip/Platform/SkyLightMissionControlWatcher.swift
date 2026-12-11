import AppKit

/// Hears the window server make and destroy windows (events 1325 and 1326, which come with no window asked for): a Mission Control opens with the making of its shield window
/// (`MissionControlShield`) and is over with the destroying of that same window.
final class SkyLightMissionControlWatcher: MissionControlWatching {
    var onChange: ((Bool) -> Void)?
    private(set) var isOpen = false

    private typealias Handler = @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?, Int32) -> Void
    private typealias Register = @convention(c) (Handler, UInt32, UnsafeMutableRawPointer?) -> CGError
    private enum Event { static let made: UInt32 = 1325, destroyed: UInt32 = 1326 }

    private var shield: CGWindowID?

    /// One for the app's life: the window server keeps the pointer it is given.
    init() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW), let register = dlsym(library, "SLSRegisterNotifyProc") else { return }
        // One that was open before the app began.
        let open = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        shield = open.first { MissionControlShield.matches($0, displays: displays) }.flatMap { $0[kCGWindowNumber as String] as? CGWindowID }
        isOpen = shield != nil
        let handler: Handler = { event, data, length, context, _ in
            // The number of the desktop stands first in these.
            guard let data, let context, length >= 12 else { return }
            let window = data.loadUnaligned(fromByteOffset: 8, as: CGWindowID.self)
            Unmanaged<SkyLightMissionControlWatcher>.fromOpaque(context).takeUnretainedValue().heard(event, window)
        }
        let context = Unmanaged.passRetained(self).toOpaque()
        for event in [Event.made, Event.destroyed] { _ = unsafeBitCast(register, to: Register.self)(handler, event, context) }
    }

    private var displays: [CGSize] { NSScreen.screens.map(\.frame.size) }

    private func heard(_ event: UInt32, _ window: CGWindowID) {
        if event == Event.made {
            guard shield == nil, let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], window) as? [[String: Any]])?.first,
                  MissionControlShield.matches(info, displays: displays) else { return }
            shield = window
            isOpen = true
            onChange?(true)
        } else if window == shield {
            shield = nil
            isOpen = false
            onChange?(false)
        }
    }
}
