import AppKit

/// Hears the left button through a global monitor: the events themselves go to WindowManager.
final class GlobalCardDragWatcher: CardDragWatching {
    private var monitor: Any?

    func start(down: @escaping () -> Void, dragged: @escaping () -> Void, up: @escaping () -> Void) {
        stop()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { event in
            switch event.type {
            case .leftMouseDown: down()
            case .leftMouseDragged: dragged()
            default: up()
            }
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }
}
