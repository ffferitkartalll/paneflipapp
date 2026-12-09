import CoreGraphics
import Foundation
import PaneFlipCore

/// Scrolls the layout with the windows themselves: at every step all the windows in front go to where their zones stand (`Parking.frame(for:shiftedBy:on:sides:)`), every app
/// written to at once (off the main thread, one app's windows one after another), the next step when the last app has answered (or after a moment: an app that does not answer is
/// left behind, not waited for). One step at a time; a step asked for while one is written replaces the one that waits, so the windows follow the display's refresh and never
/// fall behind it. An app answers when it has moved its window, not when the screen shows it: the windows of busy apps come a step late (holding the window server's updates
/// did not bring them together, it only delayed the others).
final class WindowScrollStage: ScrollStaging {
    private let windows: WindowSystem
    private let queue = DispatchQueue(label: "PaneFlip.scrollFrames", qos: .userInteractive)
    private let apps = DispatchQueue(label: "PaneFlip.scrollApps", qos: .userInteractive, attributes: .concurrent)
    /// The longest a frame waits for the apps.
    private static let longest: TimeInterval = 0.05

    private var scrolled: [ScrollWindow] = []
    private var display = CGRect.zero
    private var side = Parking.Sides(left: false, right: true)
    private var run = 0

    private let lock = NSLock()
    private var wanted: [CGWindowID: (ref: WindowRef, point: CGPoint)]?
    private var writing = false
    private var written: [CGWindowID: CGPoint] = [:]

    init(windows: WindowSystem) { self.windows = windows }

    func begin(windows: [ScrollWindow], on screen: ScreenInfo, side: Parking.Sides, covered: @escaping () -> Void) {
        scrolled = windows
        display = screen.cocoaFrame
        self.side = side
        run += 1
        lock.lock()
        written = [:]
        lock.unlock()
        DispatchQueue.main.async { covered() }
    }

    func follow(shift: CGFloat) {
        var next: [CGWindowID: (ref: WindowRef, point: CGPoint)] = [:]
        for window in scrolled {
            let origin = Parking.frame(for: window.rect, shiftedBy: shift, on: display, sides: side).origin
            next[window.ref.id] = (window.ref, CGPoint(x: origin.x.rounded(), y: origin.y.rounded()))
        }
        lock.lock()
        wanted = next
        let start = !writing
        writing = true
        lock.unlock()
        if start { queue.async { [self] in drain() } }
    }

    func glide(_ shift: @escaping (TimeInterval) -> CGFloat) { follow(shift: shift(CFAbsoluteTimeGetCurrent())) }

    /// Writes the frames asked for, the latest each time, until none is waiting.
    private func drain() {
        while true {
            lock.lock()
            guard let frame = wanted else {
                writing = false
                lock.unlock()
                return
            }
            wanted = nil
            let moving = frame.values.filter { written[$0.ref.id] != $0.point }
            lock.unlock()
            guard !moving.isEmpty else { continue }
            let group = DispatchGroup()
            for (_, sameApp) in Dictionary(grouping: moving, by: { $0.ref.pid }) {
                apps.async(group: group) { [windows] in
                    for item in sameApp { windows.setPosition(item.point, of: item.ref) }
                }
            }
            _ = group.wait(timeout: .now() + Self.longest)
            lock.lock()
            for item in moving { written[item.ref.id] = item.point }
            lock.unlock()
        }
    }

    /// The windows already stand where they were moved: the landing puts them in their zones.
    func land() -> Bool { false }

    func finish(completion: @escaping () -> Void) {
        run += 1
        let mine = run
        // After the frame that is being written.
        queue.async { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.run == mine else { return }
                self.scrolled = []
                completion()
            }
        }
    }

    func keep() { run += 1 }
}
