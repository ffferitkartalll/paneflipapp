import SwiftUI

/// Something of the system PaneFlip cannot work without: a permission, or the System Integrity Protection being off.
enum Permission: CaseIterable, Identifiable {
    case systemIntegrity
    case bootArgument
    case accessibility

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .systemIntegrity: "System Integrity Protection"
        case .bootArgument: "Boot Argument"
        case .accessibility: "Accessibility"
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .systemIntegrity: "PaneFlip does not run while System Integrity Protection is on. Restart in macOS Recovery, run “csrutil disable” in Terminal and restart."
        case .bootArgument: "Run “sudo nvram boot-args=-arm64e_preview_abi” in Terminal with System Integrity Protection off, then restart."
        case .accessibility: "Lets PaneFlip see the windows of other apps and move them into zones."
        }
    }

    /// A permission the user switches on in System Settings. The protection and the boot argument are changed outside it: there is nothing to press.
    var isGrantedInSettings: Bool { self != .systemIntegrity && self != .bootArgument }

    var symbol: String {
        switch self {
        case .systemIntegrity: "lock.shield"
        case .bootArgument: "terminal"
        case .accessibility: "accessibility"
        }
    }
}
