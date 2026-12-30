import notify

/// Whether the pointer is over a Dock bar, of any display: the payload in the Dock keeps it as the state of a notification, which is read when a scroll begins.
final class DockPayloadPointer {
    private var token: Int32 = 0

    init() { notify_register_check("dev.paneflip.dockPayload.pointer", &token) }

    deinit { notify_cancel(token) }

    var isOverDock: Bool {
        var state: UInt64 = 0
        return notify_get_state(token, &state) == NOTIFY_STATUS_OK && state != 0
    }
}
