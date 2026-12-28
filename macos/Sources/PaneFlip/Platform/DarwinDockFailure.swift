import notify

/// Hears the payload say that a part of it cannot work in the Dock it sits in (`dev.paneflip.dockPayload.failed`). For the app's life.
enum DarwinDockFailure {
    static func listen(_ heard: @escaping () -> Void) {
        var token: Int32 = 0
        notify_register_dispatch("dev.paneflip.dockPayload.failed", &token, .main) { _ in heard() }
    }
}
