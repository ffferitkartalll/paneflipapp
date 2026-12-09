import ApplicationServices
import AppKit
import PaneFlipCore

final class SystemPermissions: PermissionChecking {
    private let integrity: SystemIntegrityReading

    init(integrity: SystemIntegrityReading) { self.integrity = integrity }

    func isGranted(_ permission: Permission) -> Bool {
        switch permission {
        // A word the system does not give counts as protected.
        case .systemIntegrity: integrity.read()?.allowsDockPayload ?? false
        case .bootArgument: integrity.bootArguments().map(SystemIntegrity.allowsArm64ePayload) ?? false
        case .accessibility: AXIsProcessTrusted()
        }
    }

    func request(_ permission: Permission) {
        switch permission {
        case .systemIntegrity, .bootArgument: break
        case .accessibility:
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
    }

    func openSystemSettings(for permission: Permission) {
        let pane: String
        switch permission {
        case .systemIntegrity, .bootArgument: return
        case .accessibility: pane = "Privacy_Accessibility"
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
