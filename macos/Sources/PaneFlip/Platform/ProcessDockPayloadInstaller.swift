import Darwin
import Foundation
import OSLog
import AppKit

/// Runs the helper next to the app, which loads the payload into the Dock. Dock takes it only with the system's protection off; the helper has the
/// debugger entitlement, so no root is needed. The helper takes no arguments and finds the payload beside itself, so nothing can point it at another file.
struct ProcessDockPayloadInstaller: DockPayloadInstalling {
    private let log = Logger(subsystem: "PaneFlip", category: "dockPayload")

    func install() -> Bool { awaitEarlyLoad() || run(helper: "PaneFlipDockInstaller") }

    /// A Dock the app restarts loads the payload itself as it stands (`PaneFlipDockPreload`), so the Dock changes once: waited for (the preload gives up after 4 s), and the helper
    /// is the way for a Dock that did not get it. A Dock that holds the current payload already is left alone.
    private func awaitEarlyLoad() -> Bool {
        // A Dock that began before the app is not one the app restarted: nothing is loaded into it unasked (the payload slides it off the screen
        // before the restart). An unknown start is no reason to treat it as the app's: it is not waited for either way.
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return false }
        let owner = try? FileManager.default.attributesOfItem(atPath: DockPayloadService.defaultOwnerFile.path)[.modificationDate] as? Date
        let order = DockStartOrder(dock: startTime(of: dock.processIdentifier), app: owner?.timeIntervalSince1970)
        guard order.dockBeganBeforeApp != true else { return false }
        for _ in 0..<30 {
            if isCurrentInDock() { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
    }

    /// When a process began, from the kernel (0 when it is not known): the payload reads the same time.
    private func startTime(of pid: pid_t) -> TimeInterval {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
        return TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1_000_000
    }

    // The zone's Mission Control needs WindowManager to lay out in the zone; a WindowManager it does not know never gets here (`Permission.macOSVersion`).
    // On macOS 26 the payload in the Dock does that itself.
    func installZoneArea() -> Bool { MissionControlShield.isDocks || run(helper: "PaneFlipWindowManagerLoader") }

    private func run(helper name: String) -> Bool {
        guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else {
            log.error("the app's executable is not known")
            return false
        }
        let helper = executable.deletingLastPathComponent().appendingPathComponent(name)
        guard FileManager.default.isExecutableFile(atPath: helper.path) else {
            log.error("the helper \(name, privacy: .public) is missing")
            return false
        }
        let process = Process()
        process.executableURL = helper
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        do {
            try process.run()
        } catch {
            log.error("could not start \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return false
        }
        let message = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            let text = String(data: message, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            log.error("\(name, privacy: .public) failed: \(text, privacy: .public)")
            return false
        }
        return true
    }

    func isCurrentInDock() -> Bool {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
              let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return false }
        let payload = executable.deletingLastPathComponent().appendingPathComponent("PaneFlipDockPayload.dylib")
        guard let modified = try? payload.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
        let loaded = DockPayloadService.defaultOwnerFile.deletingLastPathComponent().appendingPathComponent("loaded")
        let stamp = "\(dock.processIdentifier) \(Int(modified.timeIntervalSince1970))"
        return (try? String(contentsOf: loaded, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == stamp
    }
}
