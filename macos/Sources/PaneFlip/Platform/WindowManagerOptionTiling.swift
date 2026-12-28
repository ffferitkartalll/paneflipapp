import Foundation

/// Switches the setting off where WindowManager reads it. What it said before is remembered first, so it goes back when the app is gone
/// (`RestoreWatcher`) or the snap trigger loses Option; nothing is written when it was off already, and one the user switched on meanwhile stays.
final class WindowManagerOptionTiling: OptionTilingControlling {
    private static let key = "EnableTilingOptionAccelerator" as CFString, windowManager = "com.apple.WindowManager" as CFString
    /// Whether the setting was there before the app switched it off (not there: on, macOS's default); none while the app has changed nothing.
    private static let beforeKey = "optionTilingWasSet"
    private let defaults: UserDefaults
    private let value: () -> Bool?
    private let setValue: (Bool?) -> Void

    init(defaults: UserDefaults = .standard, value: (() -> Bool?)? = nil, setValue: ((Bool?) -> Void)? = nil) {
        self.defaults = defaults
        self.value = value ?? { CFPreferencesCopyAppValue(Self.key, Self.windowManager) as? Bool }
        self.setValue = setValue ?? {
            CFPreferencesSetAppValue(Self.key, $0.map { $0 as CFBoolean }, Self.windowManager)
            CFPreferencesAppSynchronize(Self.windowManager)
        }
    }

    func set(blocked: Bool) {
        let now = value()
        if blocked {
            guard now != false else { return }
            defaults.set(now != nil, forKey: Self.beforeKey)
            setValue(false)
        } else {
            guard let wasSet = defaults.object(forKey: Self.beforeKey) as? Bool else { return }
            if now == false { setValue(wasSet ? true : nil) }
            defaults.removeObject(forKey: Self.beforeKey)
        }
    }
}
