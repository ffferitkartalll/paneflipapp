import Foundation
import Observation

/// Which tab the Settings window shows, and how to open it.
@Observable
final class SettingsNavigation {
    var tab: SettingsTab = .general
    /// False until the launch gate has opened (`Permission`): until then the Settings window shows nothing, so nothing can be changed from it.
    var isUnlocked = false
}
