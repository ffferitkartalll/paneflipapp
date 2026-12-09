import Foundation
import OSLog
import AppKit

/// Runs the helper next to the app, which loads the payload into the Dock. Dock takes it only with the system's protection off; the helper has the
/// debugger entitlement, so no root is needed. The helper takes no arguments and finds the payload beside itself, so nothing can point it at another file.
struct ProcessDockPayloadInstaller: DockPayloadInstalling {
    private let log = Logger(subsystem: "PaneFlip", category: "dockPayload")

    func install() -> Bool { run(helper: "PaneFlipDockInstaller") }

    // The zone's Mission Control needs WindowManager to lay out in the zone; without it (an unknown WindowManager) the rest still works.
    func installZoneArea() -> Bool { run(helper: "PaneFlipWindowManagerLoader") }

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
