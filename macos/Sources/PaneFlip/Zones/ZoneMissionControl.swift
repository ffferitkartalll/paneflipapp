import CoreGraphics
import Foundation

/// The windows of a zone shown by the system's Mission Control, inside the zone (`ZoneExposing`). Opened by the shortcut, the wheel button, the fingers and the notch;
/// Closed by the shortcut and two fingers down, and by itself (a click on a window, Escape, the fingers).
final class ZoneMissionControl: ZoneWindowsLeading {
    private let coordinator: StackCoordinator
    private let screens: ScreenProviding
    private let exposer: ZoneExposing
    private var lead: CGFloat = 0
    /// The swipe in progress closed it: one closing a swipe (a second would open it again).
    private var closedByLead = false
    /// When the zone's Mission Control was asked for last (the time since the start of the system): it is on its way until the Dock lets the zone go, or for a moment.
    private var requestedAt = -TimeInterval.infinity
    /// Mission Control with the zone is on screen, or on its way from a request.
    var isShown: Bool { isRequested || (coordinator.exposesZone && screens.isMissionControlActive) }
    /// The zone's Mission Control is on screen.
    var isOpen: Bool { coordinator.exposesZone && screens.isMissionControlActive }
    /// Whether the system's gesture is on for a readied zone to follow the fingers (`MissionControlGestureControlling`).
    var canArm = false { didSet { exposer.gesture(zoneOnly: canArm); prepare() } }
    /// Whether the zone with the focus may be readied for the gesture now (nothing else is being placed, edited or shown); set by `AppContainer`.
    var isAllowed: () -> Bool = { true }
    /// The windows of the zone asked for or readied last: those of the zone's Mission Control while it is on screen.
    private(set) var windows: [CGWindowID] = []
    /// Told when the Dock took a zone or gave it back.
    var onHeldChanged: (() -> Void)?

    /// How far up the fingers go before it opens, or down before it closes.
    private static let leadDistance: CGFloat = 40
    /// How long a request may take before Mission Control is on screen, or known not to come, when the Dock does not answer.
    private static let requestTime: TimeInterval = 2

    init(coordinator: StackCoordinator, screens: ScreenProviding, exposer: ZoneExposing) {
        self.coordinator = coordinator
        self.screens = screens
        self.exposer = exposer
        coordinator.zoneHeld = { [weak exposer] in exposer?.isHeld ?? false }
        exposer.onHeldChanged = { [weak self] in self?.heldChanged() }
        heldChanged()
    }

    /// The zone under the pointer, when it has the focus.
    var pointedZone: UUID? { coordinator.zoneID(at: screens.pointerAX).flatMap { $0 == coordinator.focusedZoneID ? $0 : nil } }

    /// The pointer is on a display with a full screen app: no Mission Control opens then, on any display.
    private var pointerOnFullScreen: Bool {
        screens.screens().first { $0.cocoaFrame.insetBy(dx: -1, dy: -1).contains(screens.pointerCocoa) }.map { $0.desktopNumber == nil } ?? false
    }

    private var isRequested: Bool { ProcessInfo.processInfo.systemUptime - requestedAt < Self.requestTime }

    /// The zone's stack while the zone is on a desktop on a screen: a display with a full screen app keeps its stacks, but gets no Mission Control.
    private func stackInView(_ zone: UUID) -> ZoneStack? { coordinator.visibleZoneIDs.contains(zone) ? coordinator.stacks[zone] : nil }

    func show(zone: UUID) {
        guard let stack = stackInView(zone) else { return }
        request(Array(stack.refs.keys)) { exposer.expose(rect: stack.rect, windows: $0) }
    }

    /// Every zone of `stacks` at once, each one's windows inside it (`LayoutMissionControl`).
    func show(layout zones: [(rect: CGRect, windows: [CGWindowID])]) {
        let held = Self.held(zones)
        request(held.flatMap(\.windows)) { _ in exposer.expose(zones: held, frames: [:]) }
    }

    /// Other zones in place of those of the layout's Mission Control on screen.
    func update(layout zones: [(rect: CGRect, windows: [CGWindowID])], frames: [CGWindowID: CGRect] = [:]) {
        let held = Self.held(zones)
        guard isOpen, held.contains(where: { !$0.windows.isEmpty }) else { return }
        windows = held.flatMap(\.windows)
        exposer.expose(zones: held, frames: frames)
    }

    /// The zones the Dock is told of: the empty ones too, so that a zone keeps its number when another gets its first window or loses its last (a window
    /// whose zone's number changed leaves Mission Control and comes back, and may lose its icon and name).
    /// shortcut: a desk with more zones than the payload holds (`zoneCapacity`) has only those with a window told; raise that limit if it is seen.
    private static func held(_ zones: [(rect: CGRect, windows: [CGWindowID])]) -> [(rect: CGRect, windows: [CGWindowID])] {
        zones.count <= 64 ? zones : zones.filter { !$0.windows.isEmpty }
    }

    private func request(_ shown: [CGWindowID], expose: ([CGWindowID]) -> Void) {
        guard !isShown, !coordinator.isScrolling, !shown.isEmpty, !pointerOnFullScreen else { return }
        requestedAt = ProcessInfo.processInfo.systemUptime
        coordinator.exposesZone = true
        windows = shown
        expose(shown)
        checkLater()
    }

    func close() { exposer.close() }

    func toggle(zone: UUID?) {
        if isOpen { close() } else if let zone { show(zone: zone) }
    }

    /// As `toggle`, for a zone that may be beyond the screen's edge (a click on its number in the Dock): the layout scrolls to it first, and it opens once it stands there.
    func toggleReaching(zone: UUID) {
        guard !isOpen, coordinator.stacks[zone]?.isParked == true else { return toggle(zone: zone) }
        // A zone scrolled away may still have the focus, and `focus` does nothing for the zone that has it.
        if coordinator.focusedZoneID == zone { _ = coordinator.onReachBeyondTheEdge?(zone, { _ in }) } else { coordinator.focus(zone: zone) }
        showWhenReached(zone, until: ProcessInfo.processInfo.systemUptime + Self.requestTime)
    }

    private func showWhenReached(_ zone: UUID, until: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self, ProcessInfo.processInfo.systemUptime < until else { return }
            if coordinator.stacks[zone]?.isParked == false, !coordinator.isScrolling { show(zone: zone) } else { showWhenReached(zone, until: until) }
        }
    }

    /// A layout is readied for the system's gesture in place of the zone, until the fingers lift.
    private(set) var isLayoutReadied = false

    func ready(layout zones: [(rect: CGRect, windows: [CGWindowID])]) {
        let held = Self.held(zones)
        guard canArm, isAllowed(), !isShown, held.contains(where: { !$0.windows.isEmpty }), !pointerOnFullScreen else { return }
        isLayoutReadied = true
        windows = held.flatMap(\.windows)
        exposer.prepare(zones: held)
    }

    func unready() { isLayoutReadied = false }

    /// Readies the zone with the focus for the system's gesture, or none: the Dock holds it when a gesture begins with the pointer on it. Called when the
    /// focus moves, a zone's windows change and a finger touches the trackpad, so it is ready before the fingers move.
    func prepare() {
        guard !isLayoutReadied else { return }
        let stack = canArm && isAllowed() && !pointerOnFullScreen ? coordinator.focusedZoneID.flatMap(stackInView).flatMap { $0.refs.isEmpty ? nil : $0 } : nil
        if let stack, !isShown { windows = Array(stack.refs.keys) }
        exposer.prepare(rect: stack?.rect, windows: stack.map { Array($0.refs.keys) } ?? [])
    }

    func moveLead(by up: CGFloat, at time: TimeInterval) {
        if isOpen {
            lead = min(0, lead + up)
            guard lead <= -Self.leadDistance, !closedByLead else { return }
            closedByLead = true
            lead = 0
            exposer.close()
            return
        }
        lead = max(0, lead + up)
        guard lead >= Self.leadDistance, let zone = pointedZone else { return }
        lead = 0
        show(zone: zone)
    }

    func endLead() {
        lead = 0
        closedByLead = false
    }

    func armLead() -> Bool { canArm }

    /// A while after a request: a Dock that holds no zone by then (its payload is not in it, or it let the request go) shows none.
    private func checkLater() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.requestTime) { [weak self] in
            guard let self, !isRequested, !exposer.isHeld else { return }
            coordinator.exposesZone = false
        }
    }

    /// The Dock took a zone or gave it back, or answered a request without one: any Mission Control is then the zone's, and a request is over once no zone is held.
    private func heldChanged() {
        if !exposer.isHeld { requestedAt = -.infinity }
        if !exposer.isHeld { coordinator.zoneJustGivenBack = true }
        coordinator.exposesZone = exposer.isHeld
        onHeldChanged?()
    }
}
