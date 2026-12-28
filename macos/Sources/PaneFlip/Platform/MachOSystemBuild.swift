import Foundation
import MachO

/// Compares the Dock (and, from macOS 27 on, WindowManager and SkyLight) of this Mac with the tables the Dock payload and the WindowManager loader work from, and looks for every
/// private function the app and the payload call (the same system libraries are in every process).
struct MachOSystemBuild: SystemBuildReading {
    var dock = "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock"
    var windowManager = "/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager"

    /// The private functions found by name, in the app and in the payload: without one of them a part of the app would be off.
    var functions = [
        "CGSNewRegionWithRect", "CoreDockSendNotification", "MTDeviceCreateList", "MTDeviceStart", "MTDeviceStop", "MTRegisterContactFrameCallbackWithRefcon",
        "MTUnregisterContactFrameCallback", "NXCloseEventStatus", "NXOpenEventStatus", "SLPSPostEventRecordTo", "SLSConnectionGetPID", "SLSCopyManagedDisplaySpaces",
        "SLSCopySpacesForWindows", "SLSDisableUpdate", "SLSGetWindowAlpha", "SLSGetWindowBounds", "SLSGetWindowLevel", "SLSGetWindowOwner", "SLSHWCaptureWindowList",
        "SLSMainConnectionID", "SLSManagedDisplayGetCurrentSpace", "SLSMoveWindow", "SLSNewWindow", "SLSOrderWindow", "SLSProcessAssignToSpace", "SLSReenableUpdate",
        "SLSRegisterNotifyProc", "SLSReleaseWindow", "SLSRequestNotificationsForWindows", "SLSSetWindowAlpha", "SLSSetWindowLevel", "SLSSetWindowTags",
        "SLSSetWindowWarp", "SLSSpaceGetType", "SLSTransactionCommit", "SLSTransactionCreate", "SLSTransactionSetGlobalVisibleWindowList",
        "SLSTransactionSetMenuBarSystemOverrideAlpha", "SLSTransactionSetWindowLockedBounds", "SLSTransactionSetWindowSystemAlpha", "SLSTransactionSetWindowWarp", "SLSWindowIsOrderedIn", "SLWindowContextCreate", "_SLPSSetFrontProcessWithOptions",
    ]

    func isKnown() -> Bool {
        #if DEBUG
        // For seeing the closed gate on a macOS that is known: `defaults write <bundle id> debugPretendUnknownMacOS -bool YES`, then start again.
        if UserDefaults.standard.bool(forKey: "debugPretendUnknownMacOS") { return false }
        #endif
        return Self.uuid(of: dock).map { DockUUIDIsKnown($0) } == true
            && (MissionControlShield.isDocks || isWindowManagerKnown()) && hasFunctions()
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

    private func hasFunctions() -> Bool {
        let libraries = ["SkyLight", "MultitouchSupport"].map { dlopen("/System/Library/PrivateFrameworks/\($0).framework/\($0)", RTLD_NOW) }
        return !libraries.contains(nil) && functions.allSatisfy { dlsym(UnsafeMutableRawPointer(bitPattern: -2), $0) != nil }   // RTLD_DEFAULT
    }

    /// What the loader changes; macOS 26 has none of it, as its Dock draws Mission Control.
    private func isWindowManagerKnown() -> Bool {
        guard Self.uuid(of: windowManager).map({ WindowManagerBuildWith($0) != nil }) == true,
              let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let list = dlsym(library, "SLSTransactionSetGlobalVisibleWindowList"),
              let menuBar = dlsym(library, "SLSTransactionSetMenuBarSystemOverrideAlpha") else { return false }
        return SkyLightStartsAreKnown(list, menuBar)
    }
}
