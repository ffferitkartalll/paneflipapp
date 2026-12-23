import CoreGraphics
import Foundation
import PaneFlipCore

/// Moves the cards of one display in a layout's open Mission Control, with the fingers or in a glide, by having them drawn moved (`CardSliding`):
/// the system is told where they come to rest as soon as that is known, so it answers the pointer there at once, and lays them out unseen while they
/// are still drawn on their way.
final class LayoutCardScroll {
    private static let glideTime: TimeInterval = 0.3
    /// Asked for in the last part of the glide, the frame takes its place while the cards still move, out of sight.
    private static let askAhead: TimeInterval = 0.08
    /// The longest the cards stay at their end for a frame that was asked for.
    private static let holdTime: TimeInterval = 0.2

    private let cards: ZoneCardPointing
    private let slider: CardSliding
    private let metronome: (ScreenInfo, @escaping () -> Bool) -> Void
    private let now: () -> TimeInterval
    private var motion: LayoutCardScroll.Motion?
    private var ticking = false
    private var whenStill: [(@escaping () -> Void) -> Void] = []
    /// Where the scroll of the moving display is, every frame: the Dock's zone bands go with it.
    var onShow: ((ScreenInfo, CGFloat) -> Void)?

    init(cards: ZoneCardPointing, slider: CardSliding, metronome: @escaping (ScreenInfo, @escaping () -> Bool) -> Void,
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.cards = cards
        self.slider = slider
        self.metronome = metronome
        self.now = now
    }

    /// The cards of `windows` go from the scroll `offset` to `target`; `arrive` tells the system, at once.
    func glide(on screen: ScreenInfo, windows: [CGWindowID], from offset: CGFloat, to target: CGFloat, arrive: @escaping () -> Void) {
        take(screen, windows, at: offset)
        motion?.gesture = nil
        head(for: target) { _ in arrive() }
    }

    /// Fingers take the cards, where they are now.
    func beginScrub(on screen: ScreenInfo, windows: [CGWindowID], offset: CGFloat, range: ClosedRange<CGFloat>) {
        take(screen, windows, at: offset)
        guard var current = motion else { return }
        current.heading = current.gesture == nil ? current.to : nil
        current.start = current.shown
        current.restedAt = nil
        current.asked = false
        current.awaited = false
        var gesture = ScrubGesture()
        gesture.limit(to: current.shown - range.upperBound ... current.shown - range.lowerBound)
        current.gesture = gesture
        current.tickedAt = now()
        motion = current
        run()
    }

    /// The content follows the fingers: to the right is positive.
    func scrub(by delta: CGFloat, at time: TimeInterval) { motion?.gesture?.add(delta, at: time) }

    /// The fingers lifted: on to the rest the swipe chose, as the layout's own scroll chooses it.
    func endScrub(rests: [CGFloat], arrive: @escaping (CGFloat) -> Void) {
        guard var current = motion, let gesture = current.gesture else { return }
        let target = StripScroller.rest(after: gesture, among: rests, start: current.start, shown: current.shown, heading: current.heading, caughtAt: current.start)
        current.gesture = nil
        motion = current
        head(for: target, arrive: arrive)
    }

    /// On to `target`.
    private func head(for target: CGFloat, arrive: (CGFloat) -> Void) {
        guard var current = motion else { return }
        current.aim(target, at: now())
        motion = current
        slider.land()   // before the system is told
        arrive(target)
        run()
    }

    /// Runs `then` once the cards are about to rest, giving it what lets them go: at once when they already have.
    func onceStill(_ then: @escaping (@escaping () -> Void) -> Void) {
        guard let current = motion else { return then({}) }
        guard current.asked else { return whenStill.append(then) }
        motion?.awaited = true
        then { [weak self] in self?.letGo(current.began) }
    }

    /// Mission Control closes: the cards are let go, and what waited for them is forgotten.
    func cancel() {
        whenStill = []
        letGo()
    }

    /// Another display is to move: the cards of this one are let go, what waits for them kept.
    private func letGo() {
        guard let current = motion else { return }
        motion = nil
        slider.drop()
        onShow?(current.screen, current.to)
    }

    /// The glide that began at `began` asked for its frame: let the cards go, unless a new glide, scrub or cancel took over meanwhile.
    private func letGo(_ began: TimeInterval) {
        guard let current = motion, current.asked, current.began == began else { return }
        guard current.restedAt != nil else {
            motion?.awaited = false   // the arrival then drops at once
            return
        }
        motion = nil
        slider.drop()
    }

    private func take(_ screen: ScreenInfo, _ windows: [CGWindowID], at offset: CGFloat) {
        if motion?.screen.key == screen.key { return }   // on its way already: from where it is
        letGo()
        let rects = cards.rects(of: windows)
        // The system's icon and name under a card, and its frame round one, go with it.
        let outlines = cards.outlines()
        let labels = cards.labels().merging(outlines) { label, _ in label }.filter { label in rects.values.contains { $0.intersects(label.value) } }
        let frames = labels.keys.filter { outlines[$0] != nil }
        slider.take(Array(rects.keys) + labels.keys.filter { outlines[$0] == nil })
        slider.takeFrames(frames)
        slider.begin(in: screen.axVisible)
        motion = Motion(screen: screen, offset: offset)
    }

    private func run() {
        guard !ticking, let screen = motion?.screen else { return }
        ticking = true
        metronome(screen) { [weak self] in self?.tick() ?? false }
    }

    private func tick() -> Bool {
        guard var current = motion else { ticking = false; return false }
        let time = now()
        // At rest the cards only wait for the frame, bounded here; nothing moves meanwhile.
        if let restedAt = current.restedAt {
            guard time - restedAt >= Self.holdTime else { return true }
            stop()
            return false
        }
        var arrived = false
        if let gesture = current.gesture {
            current.shown = FingerCatchUp.next(from: current.shown, to: current.start - gesture.offset, elapsed: time - current.tickedAt)
        } else {
            let progress = CGFloat(min(max((time - current.began) / Self.glideTime, 0), 1))
            current.shown = progress >= 1 ? current.to : current.from + (current.to - current.from) * (1 - pow(1 - progress, 3))
            arrived = progress >= 1
        }
        current.tickedAt = time
        slider.move(by: current.offset - current.shown)
        onShow?(current.screen, current.shown)
        motion = current
        // One path, also for a tick that comes late, straight at the arrival: ask for the frame before the rest, out of sight.
        if current.gesture == nil, !current.asked, time - current.began >= Self.glideTime - Self.askAhead { ask() }
        guard arrived else { return true }
        // A letGo or a new glide may have changed it meanwhile.
        guard let standing = motion else {
            ticking = false
            return false
        }
        guard standing.began == current.began, standing.gesture == nil else { return true }
        guard standing.awaited else {
            stop()
            return false
        }
        motion?.restedAt = time
        return true
    }

    /// Runs what waited for the frame, just before the cards rest.
    private func ask() {
        guard let current = motion, !current.asked else { return }
        motion?.asked = true
        let waiting = whenStill
        whenStill = []
        if !waiting.isEmpty { motion?.awaited = true }
        let began = current.began
        waiting.forEach { $0 { [weak self] in self?.letGo(began) } }
    }

    private func stop() {
        motion = nil
        ticking = false
        slider.drop()
    }
}
