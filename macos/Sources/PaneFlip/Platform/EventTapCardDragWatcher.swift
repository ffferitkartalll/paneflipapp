import CoreGraphics
import Foundation

/// Hears the left button where the Dock draws Mission Control (macOS 26): its own window takes every click there, and no global monitor hears them.
final class EventTapCardDragWatcher: CardDragWatching {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var heard: [CGEventType: () -> Void] = [:]

    func start(down: @escaping () -> Void, dragged: @escaping () -> Void, up: @escaping () -> Void) {
        stop()
        heard = [.leftMouseDown: down, .leftMouseDragged: dragged, .leftMouseUp: up]
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            if let refcon { Unmanaged<EventTapCardDragWatcher>.fromOpaque(refcon).takeUnretainedValue().hear(type) }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                          eventsOfInterest: heard.keys.reduce(0) { $0 | CGEventMask(1 << $1.rawValue) },
                                          callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func stop() {
        tap.map(CFMachPortInvalidate)
        source.map { CFRunLoopRemoveSource(CFRunLoopGetMain(), $0, .commonModes) }
        tap = nil
        source = nil
    }

    private func hear(_ type: CGEventType) {
        // The system switches a tap off when it is too slow once; switch it back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { return tap.map { CGEvent.tapEnable(tap: $0, enable: true) } ?? () }
        if let act = heard[type] { DispatchQueue.main.async(execute: act) }
    }
}
