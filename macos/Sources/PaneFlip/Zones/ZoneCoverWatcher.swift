import Foundation

/// Watches for what covers the desktop: a Mission Control of any kind, or the layout editor. The launchers go while it is there.
final class ZoneCoverWatcher {
    private let screens: ScreenProviding
    private let isScrolling: () -> Bool
    private let isEditing: () -> Bool
    private var timer: Timer?
    private var ticks = 0
    private(set) var isCovered = false
    /// Called when `isCovered` changes.
    var onChange: ((Bool) -> Void)?

    init(screens: ScreenProviding, isScrolling: @escaping () -> Bool, isEditing: @escaping () -> Bool) {
        self.screens = screens
        self.isScrolling = isScrolling
        self.isEditing = isEditing
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            guard let self else { return }
            // Mission Control is looked for every other tick, and not while windows move: it asks the window server for the windows, which waits for it (several
            // milliseconds on the main thread) and costs the glide a frame.
            ticks += 1
            if ticks % 2 == 0 && !isScrolling() || isCovered { check() }
        }
    }

    /// Asked on the timer, and at once when the Dock takes a zone or gives it back.
    func check() {
        let covered = screens.isMissionControlActive || isEditing()
        guard covered != isCovered else { return }
        isCovered = covered
        onChange?(covered)
    }
}
