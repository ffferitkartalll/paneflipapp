import Foundation
import MachO

/// Compares the Dock, WindowManager and SkyLight of this Mac with the tables the Dock payload and the WindowManager loader work from.
struct MachOSystemBuild: SystemBuildReading {
    var dock = "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock"
    var windowManager = "/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager"

    func isKnown() -> Bool {
        #if DEBUG
        // For seeing the closed gate on a macOS that is known: `defaults write <bundle id> debugPretendUnknownMacOS -bool YES`, then start again.
        if UserDefaults.standard.bool(forKey: "debugPretendUnknownMacOS") { return false }
        #endif
        return Self.uuid(of: dock).map { DockUUIDIsKnown($0) } == true
            && Self.uuid(of: windowManager).map { WindowManagerUUIDIsKnown($0) } == true
            && isSkyLightKnown()
    }

    /// The LC_UUID of the slice this Mac runs (a newer chip runs another slice of the same file, with other addresses); nil when it cannot be read.
    static func uuid(of path: String) -> [UInt8]? {
        var found: [UInt8]?
        _ = macho_best_slice(path) { header, _, _ in
            var command = UnsafeRawPointer(header) + MemoryLayout<mach_header_64>.size
            for _ in 0..<header.pointee.ncmds {
                let load = command.loadUnaligned(as: load_command.self)
                if load.cmd == LC_UUID {
                    found = withUnsafeBytes(of: command.loadUnaligned(as: uuid_command.self).uuid) { Array($0) }
                    return
                }
                command += Int(load.cmdsize)
            }
        }
        return found
    }

    private func isSkyLightKnown() -> Bool {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let list = dlsym(library, "SLSTransactionSetGlobalVisibleWindowList"),
              let menuBar = dlsym(library, "SLSTransactionSetMenuBarSystemOverrideAlpha") else { return false }
        return SkyLightStartsAreKnown(list, menuBar)
    }
}
