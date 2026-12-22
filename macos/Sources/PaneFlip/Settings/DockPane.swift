import PaneFlipCore
import SwiftUI

/// Tab: what the Dock shows.
struct DockPane: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section("Dock") {
                SettingRow(title: "Focused zone in the Dock",
                           detail: "The band over the zone in focus in the Dock, in the app's colour. The zones in view keep their band.") {
                    Toggle("Focused zone in the Dock", isOn: $settings.values.dockFocusedZoneLight).labelsHidden()
                }
            }
        }
        .formStyle(.grouped)
    }
}
