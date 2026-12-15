import CoreGraphics
import Foundation

/// Posts mouse events to WindowManager itself, so the pointer does not move. A hover is marked: the loader's code in WindowManager hands a marked
/// event to the handler that lights a card (`cardRouteCode`); a click needs none.
final class PostedZoneCards: ZoneCardPointing {
    /// The loader's `cardMark`.
    private static let mark: Int64 = 0x5046_4B59
    private var handlers: [Int64: Int64] = [:]
    private var generation = 0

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
    func hover(at point: CGPoint) {
        generation += 1
        guard let shield = shield(at: point) else { return }
        let known = handlers[shield.window]
        hover(at: point, shield: shield.window, trying: (known.map { [$0] } ?? []) + (0..<4).filter { $0 != known }, generation: generation)
    }

    private func hover(at point: CGPoint, shield: Int64, trying handlersLeft: [Int64], generation: Int) {
        guard generation == self.generation, let handler = handlersLeft.first else { return }
        post([.mouseMoved], at: point, mark: Self.mark + handler)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard let self, generation == self.generation else { return }
            if self.isFramed(point) {
                self.handlers[shield] = handler
            } else {
                self.hover(at: point, shield: shield, trying: Array(handlersLeft.dropFirst()), generation: generation)
            }
        }
    }

    /// WindowManager's only window at the normal level is the frame round a card.
    private func isFramed(_ point: CGPoint) -> Bool { window(of: "WindowManager", layer: 0, at: point) != nil }

    /// Told before a click is posted: true when a window is being moved for the card there, and the click is posted once that is done (`CardChoice`).
    var choosing: ((CGPoint, @escaping () -> Void) -> Bool)?

    func click(at point: CGPoint) {
        generation += 1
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
