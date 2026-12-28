import ApplicationServices
import AppKit
import PaneFlipCore

final class SystemPermissions: PermissionChecking {
    private let integrity: SystemIntegrityReading

    /// Read once: it cannot change while the Mac runs.
    private let isBuildKnown: Bool

    init(integrity: SystemIntegrityReading, build: SystemBuildReading) {
        self.integrity = integrity
        isBuildKnown = build.isKnown()
    }

    func isGranted(_ permission: Permission) -> Bool {
        switch permission {
        case .macOSVersion: isBuildKnown
        // A word the system does not give counts as protected.
        case .systemIntegrity: integrity.read()?.allowsDockPayload ?? false
        case .bootArgument: integrity.bootArguments().map(SystemIntegrity.allowsArm64ePayload) ?? false
        case .accessibility: AXIsProcessTrusted()
        }
    }

    func request(_ permission: Permission) {
        switch permission {
        case .macOSVersion, .systemIntegrity, .bootArgument: break
        case .accessibility:
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
    }

    func openSystemSettings(for permission: Permission) {
        let pane: String
        switch permission {
        case .macOSVersion, .systemIntegrity, .bootArgument: return
        case .accessibility: pane = "Privacy_Accessibility"
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
