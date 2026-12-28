import Foundation
import Observation
import OSLog
import PaneFlipCore

/// Puts the payload in the Dock while the app runs, and again after every restart of the Dock or of WindowManager. The payload draws other apps' windows moved along while the layout
/// scrolls (`DockPayloadWarps`); it clears them within half a second of this process ending, and the app's watcher restarts the Dock and WindowManager then (`RestoreWatcher`), so nothing of this stays.
@Observable
final class DockPayloadService {
    /// Whether the WindowManager that runs has the loader's changes: only then may the system's gesture be turned on.
    private(set) var isZoneAreaReady = false
    /// Whether the Dock that runs holds this version of the payload: only then may warps be handed to it. Read on the main thread.
    @ObservationIgnored private(set) var isPayloadReady = false
    @ObservationIgnored private let installer: DockPayloadInstalling
    @ObservationIgnored private let dock: DockProcessWatching
    @ObservationIgnored private let windowManager: DockProcessWatching
    @ObservationIgnored private let owner: DockPayloadOwner
    @ObservationIgnored private let ownerFile: URL
    @ObservationIgnored private let fileManager: FileManager
    @ObservationIgnored private let background: (@escaping () -> Void) -> Void
    @ObservationIgnored private let main: (@escaping () -> Void) -> Void
    @ObservationIgnored private let log = Logger(subsystem: "PaneFlip", category: "dockPayload")
    @ObservationIgnored private var started = false
    @ObservationIgnored private var restartedDock = false
    /// Returns once the Dock the payload sits in has slid off the screen (or after a bound).
    @ObservationIgnored private let waitForSlide: () -> Void
    /// The first payload went into the Dock that runs (the one the app restarts): it slides that Dock off the screen.
    @ObservationIgnored private var slidesDock = false
    @ObservationIgnored private var installedOnce = false
    /// Tries that failed one after another since the last new Dock or WindowManager, and whether the next one waits; both only on the installs' queue.
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var retryWaits = false
    @ObservationIgnored private var hasFailed = false
    @ObservationIgnored private let later: (@escaping () -> Void) -> Void
    /// Told once, on the main thread: a part of the app cannot work, so none of it may go on.
    @ObservationIgnored private let onFailure: () -> Void
    /// With three seconds between them, longer than a Dock or a WindowManager takes to restart.
    static let tries = 10

    init(installer: DockPayloadInstalling, dock: DockProcessWatching, windowManager: DockProcessWatching, owner: DockPayloadOwner, ownerFile: URL,
         fileManager: FileManager = .default, waitForSlide: @escaping () -> Void,
         background: @escaping (@escaping () -> Void) -> Void = DockPayloadService.serialQueue(),
         main: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) },
         later: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: $0) },
         onFailure: @escaping () -> Void) {
        self.installer = installer
        self.dock = dock
        self.windowManager = windowManager
        self.owner = owner
        self.ownerFile = ownerFile
        self.fileManager = fileManager
        self.background = background
        self.main = main
        self.waitForSlide = waitForSlide
        self.later = later
        self.onFailure = onFailure
    }

    /// One queue for every install, so two loaders never write into WindowManager at once.
    static func serialQueue() -> (@escaping () -> Void) -> Void {
        let queue = DispatchQueue(label: "PaneFlip.dockPayload")
        return { queue.async(execute: $0) }
    }

    /// Where the payload reads who asked for it: `~/Library/Application Support/PaneFlip/Dock/owner`.
    static var defaultOwnerFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/PaneFlip/Dock/owner")
    }

    /// Writes who asked for the payload, puts it in the Dock and watches for a new Dock, and for a new WindowManager: it has none of the loader's
    /// changes, without which the system's gesture would open the whole Mission Control. Nothing is put in when the owner file cannot be written
    /// (the payload would work for whoever the old file names): false then, and the app must not go on.
    @discardableResult
    func start() -> Bool {
        guard !started else { return true }
        started = true
        guard writeOwnerFile() else { return false }
        dock.watch { [weak self] in
            // shortcut: heard only once the next Dock runs (0.5 s or more); give `DockProcessWatching` an exit callback if a scroll in between shows.
            self?.main { self?.isPayloadReady = false }   // a new Dock has no payload yet
            self?.install()
        }
        windowManager.watch { [weak self] in
            self?.main { self?.isZoneAreaReady = false }   // the watcher calls on its own queue
            self?.install()
        }
        install()
        return true
    }

    /// A part of the app cannot work: the app is told, once. On the main thread.
    func fail() {
        guard !hasFailed else { return }
        hasFailed = true
        onFailure()
    }

    /// Restarts the Dock the payload was put in (queued after that install): the payload slides that Dock off the screen first, and the new Dock comes with its own.
    func restartDockSlidingAway() {
        background { [self, dock] in
            if slidesDock { waitForSlide() }
            dock.restartDock()
        }
    }

    private func install() {
        background { [self] in
            failures = 0
            tryInstall()
        }
    }

    /// On the installs' queue.
    private func tryInstall() {
        let payload = installer.install()
        if !installedOnce { installedOnce = true; slidesDock = payload }
        let zoneArea = payload && installer.installZoneArea()
        main { self.isZoneAreaReady = zoneArea }
        if payload { log.info("the Dock payload is in") } else { log.error("could not put the payload in the Dock") }
        let current = payload && ensureCurrent()
        main { self.isPayloadReady = current }
        if zoneArea && current { failures = 0 } else { tryAgain() }
    }

    /// A try can fail only because the Dock or WindowManager is just restarting, so it is made again before the app gives up.
    private func tryAgain() {
        // One that is not there is no failure: the watcher tells when it is back.
        guard dock.isRunning, windowManager.isRunning else { return }
        failures += 1
        guard failures < Self.tries else {
            log.error("gave up after \(Self.tries) tries")
            main { self.fail() }
            return
        }
        guard !retryWaits else { return }
        retryWaits = true
        later { [self] in
            background { [self] in
                retryWaits = false
                if failures > 0 { tryInstall() }
            }
        }
    }

    /// A Dock that already holds an older payload ignores the new one, so it is restarted once; the watcher then puts the current one in the new Dock.
    private func ensureCurrent() -> Bool {
        for _ in 0..<10 {
            if installer.isCurrentInDock() { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        guard !restartedDock else { return false }
        restartedDock = true
        log.info("the Dock holds an old payload, restarting the Dock")
        dock.restartDock()
        return false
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
