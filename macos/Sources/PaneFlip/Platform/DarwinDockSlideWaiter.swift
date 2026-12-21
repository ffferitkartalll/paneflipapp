import notify
import Foundation

/// Hears the payload say that the Dock it sits in has slid off the screen (`dev.paneflip.dockPayload.slid`), so that the app restarts the Dock then, not after a guessed time.
/// It listens from its creation on, so a note that comes before `wait` is not lost.
final class DarwinDockSlideWaiter {
    private let heard = DispatchSemaphore(value: 0)
    private var token: Int32 = 0

    init() {
        let heard = heard
        notify_register_dispatch("dev.paneflip.dockPayload.slid", &token, DispatchQueue.global(qos: .userInitiated)) { _ in heard.signal() }
    }

    deinit { notify_cancel(token) }

    /// Waits for the note, `timeout` seconds at most (a payload that never says it).
    func wait(timeout: TimeInterval = 3) { _ = heard.wait(timeout: .now() + timeout) }
}
