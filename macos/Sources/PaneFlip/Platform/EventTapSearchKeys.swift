import AppKit

/// Listens with an event tap.
final class EventTapSearchKeys: SearchKeyListening {
    private var tap: CFMachPort?
    private var takes: ((NSEvent) -> Bool)?
    /// Whether a search can be typed now: asked first, at every key press, so it must cost nothing.
    private let isListening: () -> Bool

    init(isListening: @escaping () -> Bool) { self.isListening = isListening }

    func start(takes: @escaping (NSEvent) -> Bool) {
        self.takes = takes
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            return Unmanaged<EventTapSearchKeys>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue), callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        // The system switches a tap off when it is too slow once; switch it back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown, isListening(), let key = NSEvent(cgEvent: event), takes?(key) == true
        else { return Unmanaged.passUnretained(event) }
        return nil
    }
}
