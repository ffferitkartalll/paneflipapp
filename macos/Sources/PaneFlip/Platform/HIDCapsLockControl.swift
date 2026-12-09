import Foundation
import IOKit
import IOKit.hidsystem

/// Maps the key with `hidutil`, which holds until the next restart. The app's watcher gives it back when the app is gone, however it went
/// (`RestoreWatcher`, `giveBack`), and the next start with the setting off clears a mapping left when even that did not run, if it is exactly ours.
/// While the setting is on it replaces any other `hidutil` key mapping.
/// `hidutil` runs off the main thread and is given two seconds; when it fails, the next `remap` tries again.
final class HIDCapsLockControl: CapsLockControlling {
    private static let capsLock = 0x700000039, f18 = 0x70000006D
    private let queue = DispatchQueue(label: "hidutil")
    private var wanted: Bool?

    /// Takes the mapping away, if it is ours, before it returns.
    func giveBack() { _ = apply(false) }

    func remap(_ enabled: Bool) {
        guard enabled != wanted else { return }
        wanted = enabled
        queue.async { [self] in
            if !apply(enabled) { DispatchQueue.main.async { [self] in wanted = nil } }
        }
    }

    /// False when `hidutil` failed to set the mapping.
    private func apply(_ enabled: Bool) -> Bool {
        if !enabled {
            // Only our own mapping is taken away.
            guard let current = Self.hidutil(["property", "--get", "UserKeyMapping"]) else { return false }
            guard Self.isOnlyOurMapping(current) else { return true }
        }
        return Self.hidutil(["property", "--set", Self.mapping(enabled)]) != nil
    }

    /// True when the answer of `hidutil --get` holds a mapping and every key in it is one of ours (Caps Lock, F18).
    /// `--get` answers once for every keyboard service, so the keys of all the mappings are read, and none but ours may be among them.
    static func isOnlyOurMapping(_ output: String) -> Bool {
        let keys = Set(output.matches(of: /HIDKeyboardModifierMapping(?:Src|Dst) = (\d+)/).compactMap { Int($0.output.1) })
        return !keys.isEmpty && keys.isSubset(of: [capsLock, f18])
    }

    private static func mapping(_ enabled: Bool) -> String {
        let keys = enabled ? "{\"HIDKeyboardModifierMappingSrc\":\(capsLock),\"HIDKeyboardModifierMappingDst\":\(f18)}" : ""
        return "{\"UserKeyMapping\":[\(keys)]}"
    }

    /// The output of `hidutil`, nil when it failed or did not answer in time.
    private static func hidutil(_ arguments: [String]) -> String? {
        let process = Process(), output = Pipe(), done = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in done.signal() }
        guard (try? process.run()) != nil else { return nil }
        guard done.wait(timeout: .now() + 2) == .success else { process.terminate(); return nil }
        guard process.terminationStatus == 0 else { return nil }
        return String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
    }

    func toggleLock() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else { return }
        defer { IOServiceClose(connect) }
        var on = false
        IOHIDGetModifierLockState(connect, Int32(kIOHIDCapsLockState), &on)
        IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), !on)
    }
}
