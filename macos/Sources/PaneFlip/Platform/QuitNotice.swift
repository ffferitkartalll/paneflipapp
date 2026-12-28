import CoreFoundation

/// Says why the app quits. The system shows it, so it stays on the screen while the app is already gone and the system is put back.
enum QuitNotice {
    static func show() {
        CFUserNotificationDisplayNotice(0, kCFUserNotificationStopAlertLevel, nil, nil, nil,
                                        String(localized: "PaneFlip has quit") as CFString,
                                        String(localized: "PaneFlip could not make all its changes to the Dock and Mission Control, so it quit. Open it again. If this happens again, install the latest PaneFlip.") as CFString,
                                        nil)
    }
}
