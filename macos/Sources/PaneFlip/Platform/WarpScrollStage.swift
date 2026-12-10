import AppKit
import PaneFlipCore

/// Scrolls the layout with the windows themselves, all of them together: the payload in the Dock moves every window in front where its zone stands, or draws it there
/// cut off at the display when it would reach another display (`WindowWarping`), in one go. A glide is drawn at every refresh of the display by a thread of its own, for the
/// moment that refresh shows, so the windows keep the display's pace however busy the main thread is. A window drawn moved stays where it is; the landing puts it in its new
/// place, and the warps go once the windows stand there. Needs the payload (the system's protection off); without it the stage is `WindowScrollStage`.
final class WarpScrollStage: NSObject, ScrollStaging {
    private let warps: WindowWarping
    /// Guards everything below that the refresh thread reads.
    private let lock = NSLock()
    private var scrolled: [ScrollWindow] = []
    private var clip = CGRect.zero
    private var display = CGRect.zero
    private var side = Parking.Sides(left: false, right: true)
    private var curve: ((TimeInterval) -> CGFloat)?
    private var began: TimeInterval = 0
    /// How long a window takes to slide into or out of the front: less than a glide, so it has arrived when the layout lands.
    private static let slide: TimeInterval = 0.22
    private let now: () -> TimeInterval
    /// What each window was last drawn as: after the finish a window keeps its warp until it really stands there, so none shows where it stood before.
    private var drawn: [CGWindowID: WindowWarp] = [:]
    private var settleUntil: TimeInterval?
    /// The longest a window that does not come to its place keeps its warp.
    private static let settleLimit: TimeInterval = 1
    /// The refresh thread's run loop, and the display link on it (touched on that thread only).
    private var loop: CFRunLoop?
    private var link: CADisplayLink?

    init(warps: WindowWarping, now: @escaping () -> TimeInterval = { CFAbsoluteTimeGetCurrent() }) {
        self.warps = warps
        self.now = now
        super.init()
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            self?.loop = CFRunLoopGetCurrent()
            RunLoop.current.add(Port(), forMode: .common)   // keeps the loop waiting while no link is on it
            ready.signal()
            while true { RunLoop.current.run(mode: .default, before: .distantFuture) }
        }
        thread.name = "PaneFlip.scrollRefresh"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
    }

    func begin(windows: [ScrollWindow], on screen: ScreenInfo, side: Parking.Sides, covered: @escaping () -> Void) {
        let refreshed = NSScreen.screens.first { $0.frame == screen.cocoaFrame } ?? NSScreen.main
        lock.lock()
        scrolled = windows
        // The whole display, in the top-left coordinates the windows are given in.
        clip = CGRect(x: screen.cocoaFrame.minX, y: screen.axVisible.minY, width: screen.cocoaFrame.width, height: screen.axVisible.height)
        display = screen.cocoaFrame
        self.side = side
        curve = nil
        settleUntil = nil
        began = now()
        send(0)
        lock.unlock()
        let link = refreshed?.displayLink(target: self, selector: #selector(refresh(_:)))
        onLoop { [self] in
            self.link?.invalidate()
            self.link = link
            link?.add(to: .current, forMode: .default)
        }
        DispatchQueue.main.async { covered() }
    }

    func follow(shift: CGFloat) {
        lock.lock()
        curve = nil
        send(shift)
        lock.unlock()
    }

    func glide(_ shift: @escaping (TimeInterval) -> CGFloat) {
        lock.lock()
        curve = shift
        lock.unlock()
    }

    /// The payload puts every window where it was drawn and takes its warp off, in one update of the screen: no window is drawn anywhere else in between.
    func land() -> Bool {
        lock.lock()
        curve = nil
        drawn = [:]
        warps.land()
        lock.unlock()
        return true
    }

    func finish(completion: @escaping () -> Void) {
        lock.lock()
        curve = nil
        scrolled = []
        settleUntil = CFAbsoluteTimeGetCurrent() + Self.settleLimit
        lock.unlock()
        completion()
    }

    /// A finish lets go at once: there is nothing under way to call off.
    func keep() {}

    /// A refresh of the display: the glide where it stands when this refresh shows.
    @objc private func refresh(_ link: CADisplayLink) {
        let shows = CFAbsoluteTimeGetCurrent() + (link.targetTimestamp - CACurrentMediaTime())
        lock.lock()
        defer { lock.unlock() }
        if let curve { return send(curve(shows)) }
        guard let settleUntil else { return }
        // Each warp goes when its window really stands where it is drawn (the apps move them one by one, some late), every one at the limit.
        let standing = Self.frames(of: Array(drawn.keys))
        let late = CFAbsoluteTimeGetCurrent() > settleUntil
        let waiting = drawn.filter { id, warp in
            guard !late, let real = standing[id] else { return false }
            return abs(real.minX - warp.target.minX) > 1 || abs(real.minY - warp.target.minY) > 1
        }
        // Sent again at every refresh: a warp is drawn from where its window stood when it was sent, so a window the app has just moved would be drawn off by as much.
        drawn = waiting
        warps.warp(Array(waiting.values))
        if waiting.isEmpty {
            self.settleUntil = nil
            link.invalidate()
            self.link = nil
        }
    }

    /// Hands the payload where every window is drawn; called with the lock held. Sent at every refresh even when nothing moved: the landing moves the windows
    /// themselves under their warps, and a warp is drawn from where its window stood when it was sent.
    private func send(_ shift: CGFloat) {
        let progress = min(max((now() - began) / Self.slide, 0), 1)
        let eased = 1 - pow(1 - progress, 3)
        let next = scrolled.map { window in
            // A window that has gone out of view keeps a point on the display, as it does for real: a warp with nothing to show would be dropped, and the window
            // drawn where it really stands.
            var target = window.to ?? Parking.frame(for: window.rect, shiftedBy: shift.rounded(), on: display, sides: side)
            if let from = window.from ?? (window.to == nil ? nil : window.rect) {
                target.origin = CGPoint(x: from.minX + (target.minX - from.minX) * eased, y: from.minY + (target.minY - from.minY) * eased)
            }
            return WindowWarp(window: window.ref.id, size: window.rect.size,
                              target: CGRect(x: target.minX.rounded(), y: target.minY.rounded(), width: target.width, height: target.height), clip: clip)
        }
        drawn = Dictionary(next.map { ($0.window, $0) }, uniquingKeysWith: { first, _ in first })
        warps.warp(next)
    }

    /// Where the windows really stand now, in top-left coordinates (one ask of the window server for all of them).
    static func frames(of ids: [CGWindowID]) -> [CGWindowID: CGRect] {
        // The window server wants the bare numbers as the array's values, not boxed ones.
        var values = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard let numbers = CFArrayCreate(nil, &values, values.count, nil),
              let list = CGWindowListCreateDescriptionFromArray(numbers) as? [[String: Any]] else { return [:] }
        var frames: [CGWindowID: CGRect] = [:]
        for info in list {
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { continue }
            frames[id] = rect
        }
        return frames
    }

    private func onLoop(_ work: @escaping () -> Void) {
        guard let loop else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue, work)
        CFRunLoopWakeUp(loop)
    }
}
