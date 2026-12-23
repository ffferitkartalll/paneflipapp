import CoreGraphics
import Foundation

/// Posts mouse events to WindowManager itself, so the pointer does not move. A hover is marked: the loader's code in WindowManager hands a marked
/// event to the handler that lights a card (`cardRouteCode`); a click needs none.
final class PostedZoneCards: ZoneCardPointing {
    /// The loader's `cardMark`.
    private static let mark: Int64 = 0x5046_4B59
    private var handlers: [Int64: Int64] = [:]
    private var generation = 0
    /// The `then`s of hovers taken over by a newer one, run when it ends.
    private var pending: [() -> Void] = []
    /// Whether the cards are held during a slide (set by `CardSliding.begin` and `drop`).
    var held = false
    /// The system's frames round the cards when they were taken, where they were drawn then (set by `takeFrames`).
    var takenFrames: [CGRect] = []
    /// How far the cards are drawn from where they were taken (set by `move(by:)`).
    var movedBy: CGFloat = 0

    /// Only the cards in sight: the layout's Mission Control lays those of the screens beyond the edges out of it.
    func frames(of windows: [CGWindowID]) -> [CGWindowID: CGRect] {
        WarpScrollStage.frames(of: windows).filter { frame in
            var count: UInt32 = 0
            return CGGetDisplaysWithPoint(CGPoint(x: frame.value.midX, y: frame.value.midY), 0, nil, &count) == .success && count > 0
        }
    }

    func rects(of windows: [CGWindowID]) -> [CGWindowID: CGRect] { WarpScrollStage.frames(of: windows) }

    func sizes(of windows: [CGWindowID]) -> [CGWindowID: CGSize] { WarpScrollStage.frames(of: windows).mapValues(\.size) }

    /// WindowManager draws each icon and name in a window of its own, at layer 17.
    func labels() -> [CGWindowID: CGRect] { managerWindows(layer: 17) }

    /// Its frame round the card under the pointer is one at layer 0.
    func outlines() -> [CGWindowID: CGRect] { managerWindows(layer: 0) }

    private func managerWindows(layer: Int) -> [CGWindowID: CGRect] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.reduce(into: [:]) { windows, info in
            guard info[kCGWindowOwnerName as String] as? String == "WindowManager", info[kCGWindowLayer as String] as? Int == layer,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds),
                  let window = info[kCGWindowNumber as String] as? CGWindowID else { return }
            windows[window] = rect
        }
    }

    /// WindowManager has one such handler for each display it lays cards out on, the newest ones told apart by the mark; one told a point of another
    /// display takes the frame away. So they are tried one after the other until the frame shows round the point, and the one that did it is tried
    /// first on that display afterwards (the display's shield window is a new one for every Mission Control).
    func hover(at point: CGPoint, then: @escaping () -> Void) {
        generation += 1
        let mine = generation
        pending.append(then)
        guard let shield = shield(at: point) else { return finish() }
        let known = handlers[shield.window]
        let trying = (known.map { [$0] } ?? []) + (0..<4).filter { $0 != known }
        // A held card is already at the point when where it was taken, moved along, covers it: let go first (the frame comes back in sight on the right
        // card), then hover plainly. `then` may raise the generation, so this hover keeps its own number.
        if held, takenFrames.contains(where: { $0.offsetBy(dx: movedBy, dy: 0).contains(point) }) {
            finish()
            hover(at: point, shield: shield.window, trying: trying, generation: mine, before: nil, looks: 0)
            return
        }
        hover(at: point, shield: shield.window, trying: trying, generation: mine, before: held ? Set(outlines().keys) : nil, looks: 0)
    }

    /// Runs what the hovers that ended or were taken over asked for.
    private func finish() {
        let all = pending
        pending = []
        all.forEach { $0() }
    }

    private func hover(at point: CGPoint, shield: Int64, trying handlersLeft: [Int64], generation: Int, before: Set<CGWindowID>?, looks: Int) {
        guard generation == self.generation else { return }
        guard let handler = handlersLeft.first else {
            // Every handler was tried and the frame was not got there.
            let retry = held
            finish()
            if retry, !held { hover(at: point, then: {}) }
            return
        }
        if looks == 0 { post([.mouseMoved], at: point, mark: Self.mark + handler) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in
            guard let self, generation == self.generation else { return }
            let outlines = self.outlines()
            // While held the frame out of sight has no usable position, but a new frame is always a new window.
            let fresh = self.held && !outlines.isEmpty && before.map { Set(outlines.keys).isDisjoint(with: $0) } == true
            if outlines.values.contains(where: { $0.contains(point) }) || fresh {
                self.handlers[shield] = handler
                // A key within this hold must find the frame here: as if it were taken at the card's middle.
                if fresh { self.takenFrames = [CGRect(x: point.x - self.movedBy - 1, y: point.y - 1, width: 2, height: 2)] }
                self.finish()
            } else if looks + 1 < 3 {
                self.hover(at: point, shield: shield, trying: handlersLeft, generation: generation, before: before, looks: looks + 1)
            } else {
                self.hover(at: point, shield: shield, trying: Array(handlersLeft.dropFirst()), generation: generation, before: before, looks: 0)
            }
        }
    }

    /// Told before a click is posted: true when a window is being moved for the card there, and the click is posted once that is done (`CardChoice`).
    var choosing: ((CGPoint, @escaping () -> Void) -> Bool)?

    func click(at point: CGPoint) {
        generation += 1
        finish()
        let post = { [self] in self.post([.leftMouseDown, .leftMouseUp], at: point, mark: 0) }
        if choosing?(point, post) != true { post() }
    }

    func post(_ types: [CGEventType], at point: CGPoint, mark: Int64) { post(types, at: point, marks: [mark]) }

    /// One look for the window to post to, however many marks: the look takes longer than a frame has.
    func post(_ types: [CGEventType], at point: CGPoint, marks: [Int64]) {
        guard let shield = shield(at: point) else { return }
        for (mark, type) in marks.flatMap({ mark in types.map { (mark, $0) } }) {
            guard let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: point, mouseButton: .left) else { return }
            event.setIntegerValueField(.eventSourceUserData, value: mark)
            event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: shield.window)
            event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: shield.window)
            if type != .mouseMoved, mark == 0 { event.setIntegerValueField(.mouseEventClickState, value: 1) }
            event.postToPid(shield.process)
        }
    }

    /// The window Mission Control keeps over the display with `point` (WindowManager's, at layer 19), and its process.
    private func shield(at point: CGPoint) -> (window: Int64, process: pid_t)? { window(of: "WindowManager", layer: 19, at: point) }

    private func window(of owner: String, layer: Int, at point: CGPoint) -> (window: Int64, process: pid_t)? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for info in list {
            guard info[kCGWindowOwnerName as String] as? String == owner, info[kCGWindowLayer as String] as? Int == layer,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds), rect.contains(point),
                  let window = info[kCGWindowNumber as String] as? Int64, let process = info[kCGWindowOwnerPID as String] as? pid_t else { continue }
            return (window, process)
        }
        return nil
    }
}
