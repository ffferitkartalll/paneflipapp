import AppKit
import IOKit
import IOKit.hidsystem

/// Turns the gesture on where it works and not where System Settings reads it: the trackpad's three-finger swipe up at the HID level (the stored
/// trackpad setting is left off) and the Dock's Mission Control gesture key, which WindowManager reads. What the key said before is remembered, so
/// both go back when the app is gone (`RestoreWatcher`), and when it starts with the gesture off; nothing is written when nothing was changed, and the
/// key is left as it is when the user changed the trackpad's setting meanwhile (System Settings wrote it then).
final class HIDMissionControlGesture: MissionControlGestureControlling {
    private static let swipeKey = "TrackpadThreeFingerVertSwipeGesture" as CFString, trackpad = "com.apple.AppleMultitouchTrackpad" as CFString
    private static let dockKey = "showMissionControlGestureEnabled" as CFString, dock = "com.apple.dock" as CFString
    /// The Dock's key before the app turned it on (-1: not set), and the trackpad's setting then; none while the app has changed nothing.
    private static let beforeKey = "dockGestureBefore", trackpadKey = "dockGestureTrackpad"
    private let defaults: UserDefaults
    private let swipe: (Int) -> Bool
    private let trackpadSetting: () -> [Int]
    private let dockValue: () -> Bool?
    private let setDockValue: (Bool?) -> Void
    private var enabled = false

    init(defaults: UserDefaults = .standard, swipe: ((Int) -> Bool)? = nil, trackpadSetting: (() -> [Int])? = nil, dockValue: (() -> Bool?)? = nil, setDockValue: ((Bool?) -> Void)? = nil) {
        self.defaults = defaults
        self.swipe = swipe ?? Self.setSwipe
        // Three fingers first (what the HID parameter goes back to), then four: the two ways System Settings can have the gesture.
        self.trackpadSetting = trackpadSetting ?? {
            [Self.swipeKey, "TrackpadFourFingerVertSwipeGesture" as CFString].map { CFPreferencesCopyAppValue($0, Self.trackpad) as? Int ?? 0 }
        }
        self.dockValue = dockValue ?? { CFPreferencesCopyAppValue(Self.dockKey, Self.dock) as? Bool }
        self.setDockValue = setDockValue ?? Self.setDock
    }

    func set(on: Bool) -> Bool {
        if on {
            guard !enabled else { return true }
            enabled = swipe(2)
            guard enabled else { return false }
            if defaults.object(forKey: Self.beforeKey) == nil {
                defaults.set(dockValue().map { $0 ? 1 : 0 } ?? -1, forKey: Self.beforeKey)
                defaults.set(trackpadSetting(), forKey: Self.trackpadKey)
            }
            setDockValue(true)
        } else {
            enabled = false
            guard let before = defaults.object(forKey: Self.beforeKey) as? Int else { return false }
            let setting = trackpadSetting()
            _ = swipe(setting.first ?? 0)
            // shortcut: Mission Control alone switched on in System Settings while App Exposé keeps the trackpad's value is taken back; it cannot be told from the app's own write.
            if setting == defaults.array(forKey: Self.trackpadKey) as? [Int], dockValue() == true { setDockValue(before < 0 ? nil : before == 1) }
            defaults.removeObject(forKey: Self.beforeKey)
            defaults.removeObject(forKey: Self.trackpadKey)
        }
        return enabled
    }

    private static func setSwipe(_ value: Int) -> Bool {
        // The calls are looked up by name: the header marks them deprecated, and the system has no other way to set this parameter.
        typealias Open = @convention(c) () -> mach_port_t
        typealias Close = @convention(c) (mach_port_t) -> Void
        guard let open = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "NXOpenEventStatus"), let close = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "NXCloseEventStatus") else { return false }
        let handle = unsafeBitCast(open, to: Open.self)()
        defer { unsafeBitCast(close, to: Close.self)(handle) }
        return IOHIDSetCFTypeParameter(handle, swipeKey, value as CFNumber) == KERN_SUCCESS
    }

    private static func setDock(_ on: Bool?) {
        CFPreferencesSetAppValue(dockKey, on.map { $0 as CFBoolean }, dock)
        CFPreferencesAppSynchronize(dock)
    }
}
