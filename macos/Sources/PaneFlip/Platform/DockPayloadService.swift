import Foundation
import notify
import OSLog
import PaneFlipCore

/// Puts the payload in the Dock while the app runs, and again after every restart of the Dock. The payload takes the shadow and the one-point outline
/// off the windows of other apps; it restores them within half a second of this process ending, so there is nothing to do at quit.
final class DockPayloadService {
    private let installer: DockPayloadInstalling
    private let dock: DockProcessWatching
    private let owner: DockPayloadOwner
    private let ownerFile: URL
    private let fileManager: FileManager
    private let background: (@escaping () -> Void) -> Void
    private let log = Logger(subsystem: "PaneFlip", category: "dockPayload")
    private let windowIDs: () -> Set<UInt32>
    private let windowIDsFile: URL
    private var lastWrittenWindowIDs: Set<UInt32>?
    private var timer: DispatchSourceTimer?
    private var started = false
    /// The owner file (and its folder) was written: the window list can be.
    private var ready = false
    private var restartedDock = false

    init(installer: DockPayloadInstalling, dock: DockProcessWatching, owner: DockPayloadOwner, ownerFile: URL,
         fileManager: FileManager = .default,
         windowIDs: @escaping () -> Set<UInt32> = { [] },
         background: @escaping (@escaping () -> Void) -> Void = { DispatchQueue(label: "PaneFlip.dockPayload").async(execute: $0) }) {
        self.installer = installer
        self.dock = dock
        self.owner = owner
        self.ownerFile = ownerFile
        self.fileManager = fileManager
        self.windowIDs = windowIDs
        self.windowIDsFile = ownerFile.deletingLastPathComponent().appendingPathComponent("windows")
        self.background = background
    }

    /// Tells the payload to tag the windows of the zones again at once: the window server gives a window that was moved or raised its shadow back, which the payload would
    /// take off only at its next round, half a second later (a large shadow showed for a moment at the end of a scroll).
    static func retag() { notify_post("dev.paneflip.dockPayload.retag") }

    /// Where the payload reads who asked for it: `~/Library/Application Support/PaneFlip/Dock/owner`.
    static var defaultOwnerFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/PaneFlip/Dock/owner")
    }

    /// Writes who asked for the payload, puts it in the Dock and watches for a new Dock. Nothing is put in when the owner file cannot be written:
    /// the payload would work for whoever the old file names.
    func start() {
        guard !started else { return }
        started = true
        guard writeOwnerFile() else { return }
        ready = true
        writeWindowIDs(force: true)
        dock.watch { [weak self] in self?.install() }
        install()
        startWindowIDsRefresh()
    }

    /// The payload reads the window list again and again; keep it current, writing only when the set of in-zone windows changes.
    private func startWindowIDsRefresh() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "PaneFlip.dockPayload"))
        timer.schedule(deadline: .now() + 0.5, repeating: 0.5)
        // The window list is read on the main thread; it is only written again when the set changes.
        timer.setEventHandler { [weak self] in DispatchQueue.main.async { self?.writeWindowIDs(force: false) } }
        timer.resume()
        self.timer = timer
    }

    /// Writes which window numbers are in a zone (`~/Library/Application Support/PaneFlip/Dock/windows`, one per line).
    func writeWindowIDs(force: Bool) {
        guard ready else { return }
        let ids = windowIDs()
        guard force || ids != lastWrittenWindowIDs else { return }
        let text = ids.sorted().map(String.init).joined(separator: "\n")
        do {
            try (text + "\n").write(to: windowIDsFile, atomically: true, encoding: .utf8)
            lastWrittenWindowIDs = ids
        } catch {
            log.error("could not write the Dock payload's window list: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func install() {
        background { [self, installer, log] in
            if installer.install() {
                log.info("the Dock payload is in")
                self.ensureCurrent()
            } else {
                log.error("could not put the payload in the Dock")
            }
        }
    }

    /// A Dock that already holds an older payload ignores the new one, so it is restarted once; the watcher then puts the current one in the new Dock.
    private func ensureCurrent() {
        for _ in 0..<10 {
            if installer.isCurrentInDock() { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        guard !restartedDock else { return }
        restartedDock = true
        log.info("the Dock holds an old payload, restarting the Dock")
        dock.restartDock()
    }

    private func writeOwnerFile() -> Bool {
        do {
            try fileManager.createDirectory(at: ownerFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try owner.text.write(to: ownerFile, atomically: true, encoding: .utf8)
            return true
        } catch {
            log.error("could not write the Dock payload's owner file: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
