import CoreGraphics
import Foundation
import PaneFlipCore

/// Scrolls with `preferred` while it can be used, else with `fallback`. Asked at every `begin` (the Dock payload comes and goes while the app runs);
/// the rest of a scroll goes to the stage that began it.
final class FallbackScrollStage: ScrollStaging {
    private let preferred: ScrollStaging
    private let fallback: ScrollStaging
    private let isAvailable: () -> Bool
    private var current: ScrollStaging

    init(preferred: ScrollStaging, fallback: ScrollStaging, isAvailable: @escaping () -> Bool) {
        self.preferred = preferred
        self.fallback = fallback
        self.isAvailable = isAvailable
        current = fallback
    }

    func begin(windows: [ScrollWindow], on screen: ScreenInfo, side: Parking.Sides, covered: @escaping () -> Void) {
        current = isAvailable() ? preferred : fallback
        current.begin(windows: windows, on: screen, side: side, covered: covered)
    }

    func follow(shift: CGFloat) { current.follow(shift: shift) }

    func glide(_ shift: @escaping (TimeInterval) -> CGFloat) { current.glide(shift) }

    /// A preferred stage that lost what it needs during the scroll has placed nothing: the windows are moved by the caller.
    func land() -> Bool {
        let placed = current.land()
        return placed && (current !== preferred || isAvailable())
    }

    func finish(completion: @escaping () -> Void) { current.finish(completion: completion) }

    func keep() { current.keep() }
}
