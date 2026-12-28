import SwiftUI

/// Something of the system PaneFlip cannot work without: a macOS it was made for, a permission, or the System Integrity Protection being off.
enum Permission: CaseIterable, Identifiable {
    case macOSVersion
    case systemIntegrity
    case bootArgument
    case accessibility

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .macOSVersion: "macOS Version"
        case .systemIntegrity: "System Integrity Protection"
        case .bootArgument: "Boot Argument"
        case .accessibility: "Accessibility"
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .macOSVersion: "PaneFlip runs only on the macOS versions it was made for. If yours is not one of them, install the latest PaneFlip or wait for its next version."
        case .systemIntegrity: "PaneFlip does not run while System Integrity Protection is on. Restart in macOS Recovery, run “csrutil disable” in Terminal and restart."
        case .bootArgument: "Run “sudo nvram boot-args=-arm64e_preview_abi” in Terminal with System Integrity Protection off, then restart."
        case .accessibility: "Lets PaneFlip see the windows of other apps and move them into zones."
        }
    }

    /// A permission the user switches on in System Settings. The others are changed outside it: there is nothing to press.
    var isGrantedInSettings: Bool { self == .accessibility }

    var symbol: String {
        switch self {
        case .macOSVersion: "apple.logo"
        case .systemIntegrity: "lock.shield"
        case .bootArgument: "terminal"
        case .accessibility: "accessibility"
        }
    }
}
