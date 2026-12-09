import PaneFlipCore
import SwiftUI

/// Tab: what the trackpad (and the mouse) moves through the windows and the zones beyond the screen with, and how fast.
struct TrackpadPane: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section("Trackpad") {
                SliderSettingRow(title: "Trackpad speed",
                                 detail: "How far the content goes for the same stroke of the fingers. It also follows the tracking speed set for the system's trackpad.",
                                 value: $settings.values.trackpadSpeed, range: AppSettings.trackpadSpeedRange,
                                 step: AppSettings.trackpadSpeedStep, unit: "×")
                SettingRow(title: "Move with",
                           detail: settings.values.trackpadMethod == .keysAndTwoFingers
                               ? "Hold the scroll keys (set in the Shortcuts tab) and scroll with two fingers."
                               : "Swipe up with three fingers to see a zone's windows. With four fingers, swipe sideways to slide to the screens beyond the screen, and up for the grid of the layout. No keys are needed.",
                           controlBelow: true) {
                    FullWidthSegments(selection: $settings.values.trackpadMethod,
                                      options: TrackpadMethod.allCases.map { ($0, $0.title) })
                        .accessibilityLabel("Move with")
                }
            }
            .disabled(!settings.values.placementEnabled)
        }
        .formStyle(.grouped)
    }
}
