import AppKit
import SwiftUI

/// Gives every zone that holds a window the edge and the shadow of a card of the grid (`CardEdge`): with the Dock payload loaded the windows of zones have no shadow and
/// no outline of their own (`DockPayloadService`), so each zone carries them, on a click-through panel just above the zone's front window (`ZoneEdgeView`): the shadow and
/// the dark line round the zone, the light line over its edge. The edge is never handed over to anything else: it stays while the zone's windows are switched, goes above
/// a grid and follows the card of the zone's front window as the grid opens and closes (`follow`), and moves with the pictures while the layout scrolls (`beginScroll`).
final class ZoneFrames: ZonePresenting {
    private let coordinator: StackCoordinator
    private let screens: ScreenProviding
    private let screensNow: () -> [ScreenInfo]
    private let edges: CardEdgePicturing
    private var panels: [UUID: NSPanel] = [:]
    /// Mission Control or App Exposé is open: the edges are faded out.
    private var hidden = false
    private var missionControlAsked = (at: Date.distantPast, active: false)
    private var timer: Timer?
    private var missionControlTimer: Timer?
    private var clickMonitor: Any?
    private var mouseMonitor: Any?
    /// The zones whose edge follows the front card of their grid: above the grid, laid out by it.
    private var following: [UUID: ZoneEdgeFollow] = [:]
    /// The zones whose edge moves with the pictures of the layout's scroll.
    private var scrolling: Set<UUID> = []
    /// The zones whose windows slide (pictures on the stage above the windows): their edges stand just above the pictures.
    private var lifted: Set<UUID> = []
    /// Counts the lowerings of each zone's edge: a slide that begins again calls off the one under way.
    private var lowerings: [UUID: Int] = [:]

    init(coordinator: StackCoordinator, screens: ScreenProviding, screensNow: @escaping () -> [ScreenInfo], edges: CardEdgePicturing) {
        self.coordinator = coordinator
        self.screens = screens
        self.screensNow = screensNow
        self.edges = edges
    }

    /// Lays the frames out again every half second (a window that came, a new front window); the window server is asked nothing unless something changed.
    func start() {
        guard timer == nil else { return }
        edges.onChange = { [weak self] in
            guard let self else { return }
            for panel in panels.values {
                if let host = Self.host(of: panel) { host.rootView = host.rootView }   // drawn again in the new appearance
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.zonesDidChange() }
        missionControlTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.watchMissionControl() }
        // A window brought forward by a click or another app goes over its zone's outline: put back on it at once.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.soon()
        }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] _ in self?.soon() }
        // A click on a grid raises its panel above the edges that follow its cards (same level): they are put above it again, or their frames would lie under the cards.
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            DispatchQueue.main.async { self?.raiseFollowing() }
            return event
        }
        zonesDidChange()
    }

    private func raiseFollowing() {
        for id in following.keys { panels[id]?.orderFrontRegardless() }
    }

    // MARK: Grids

    /// A grid of the zone's windows opens: the zone's edge goes above it and follows a card of it (`ZoneEdgeView`), the panel made as large as where the card may go, drawn
    /// so that nothing moves meanwhile. A grid's panel goes just below the returned window.
    func follow(zone: UUID, _ follow: ZoneEdgeFollow) -> Int? {
        guard let panel = panels[zone], let host = Self.host(of: panel) else { return nil }
        following[zone] = follow
        reshape(panel, host, ZoneEdgeView(panel: Self.room(round: follow.area), zone: host.rootView.zone, follow: follow, edges: edges))
        panel.level = .statusBar   // the grids' level: above the Dock and the menu bar
        panel.orderFrontRegardless()
        return panel.windowNumber
    }

    /// The grid is gone and the windows are back: the zone's edge goes back round the zone, among the windows.
    func stopFollowing(zone: UUID) {
        guard following.removeValue(forKey: zone) != nil, let panel = panels[zone], let host = Self.host(of: panel) else { return }
        reshape(panel, host, drawing(of: host.rootView.zone))
        panel.level = .normal
        zonesDidChange()
    }

    // MARK: A zone's windows switched

    /// The windows of the zone at `zone` (top-left origin) slide as pictures on `stagePanel`, above the windows: the zone's edge goes just above them and stays where it is,
    /// so that the pictures slide under the very same edge.
    func lift(zone: CGRect, above stagePanel: Int) {
        guard let stack = coordinator.visibleStacks.first(where: { $0.rect == zone }), let panel = panels[stack.id], following[stack.id] == nil,
              !scrolling.contains(stack.id) else { return }
        lifted.insert(stack.id)
        lowerings[stack.id, default: 0] += 1   // a lowering under way is called off
        panel.level = NSApp.window(withWindowNumber: stagePanel)?.level ?? .normal
        panel.order(.above, relativeTo: stagePanel)
    }

    /// The pictures are gone: the zone's edge goes back among the windows, just above the window in front, once its app has raised it (it does so a moment after the
    /// pictures go; lowered at once, the edge was under it for a frame or two, measured). Not if the zone's windows slide again meanwhile.
    func lower(zone: CGRect) {
        guard let stack = coordinator.stacks.values.first(where: { $0.rect == zone }), lifted.contains(stack.id) else { return }
        let id = stack.id
        lowerings[id, default: 0] += 1
        let mine = lowerings[id]
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.raiseTime) { [weak self] in
            guard let self, lowerings[id] == mine, lifted.remove(id) != nil, let panel = panels[id], let stack = coordinator.stacks[id] else { return }
            panel.level = .normal
            if let front = stack.activeID { panel.order(.above, relativeTo: Int(front)) }
        }
    }

    /// How long an app takes to raise the window put in front of its zone.
    private static let raiseTime: TimeInterval = 0.3

    // MARK: The layout's scroll

    /// The layout begins to scroll: the edges of the zones whose front windows are pictured (where they stand now, top-left origin) go just above the pictures
    /// (`stagePanel`), each panel made as wide as the screen as well, so that the edge can move along it; a zone beyond the screen's edge gets its panel now, its edge out of
    /// sight until it comes in.
    func beginScroll(fronts: [CGWindowID: CGRect], screen: CGRect, above stagePanel: Int) {
        let level = NSApp.window(withWindowNumber: stagePanel)?.level ?? .normal   // among the windows, or above them all when nothing stands in front of the pictures
        for (window, rect) in fronts {
            guard let stack = coordinator.stacks.values.first(where: { $0.activeID == window }), following[stack.id] == nil else { continue }
            let panel = panels[stack.id] ?? make(for: stack.id)
            guard let host = Self.host(of: panel) else { continue }
            scrolling.insert(stack.id)
            let along = CGRect(x: min(rect.minX, screen.minX), y: rect.minY, width: max(rect.maxX, screen.maxX) - min(rect.minX, screen.minX), height: rect.height)
            reshape(panel, host, ZoneEdgeView(panel: Self.room(round: along), zone: rect, follow: nil, edges: edges))
            panel.level = level
            panel.order(.above, relativeTo: stagePanel)
        }
    }

    /// The pictures have moved `shift` points from where they were when the scroll began; called in the same transaction, so that the edges move in the same frame.
    func scroll(by shift: CGFloat) {
        for id in scrolling {
            panels[id]?.contentView?.layer?.sublayerTransform = CATransform3DMakeTranslation(shift, 0, 0)
        }
    }

    /// The pictures are gone and the windows are in their places: each edge is drawn round its zone where it now stands, and the zones out of sight lose theirs.
    /// The panel keeps its size: the drawing is put where the zone now stands and the move taken off in one transaction, drawn at once, so that nothing on screen
    /// changes (a panel made smaller at the same moment came a frame apart from its drawing, which showed a large shadow inside a zone for that frame).
    func endScroll() {
        guard !scrolling.isEmpty else { return }
        let ended = scrolling
        scrolling = []
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in ended {
            guard let panel = panels[id], let host = Self.host(of: panel), let stack = coordinator.stacks[id] else {
                remove(id)
                continue
            }
            host.rootView = ZoneEdgeView(panel: host.rootView.panel, zone: stack.rect, follow: nil, edges: edges)
            host.layoutSubtreeIfNeeded()
            panel.contentView?.layer?.sublayerTransform = CATransform3DIdentity
            panel.level = .normal
        }
        CATransaction.commit()
        zonesDidChange()
    }

    // MARK: Laying out

    /// Mission Control or App Exposé is open. It costs a window list, so it is asked only while an edge is on screen (or faded out), and at most every 0.3 s.
    private func missionControlIsOpen() -> Bool {
        guard hidden || panels.values.contains(where: \.isVisible) else { return false }
        if Date().timeIntervalSince(missionControlAsked.at) > 0.3 { missionControlAsked = (Date(), screens.isMissionControlActive) }
        return missionControlAsked.active
    }

    /// Mission Control and App Exposé lay the windows out themselves: no edges over them (they fade out, and come back, ordered above their windows again, when it is closed).
    /// On a timer of its own, quicker than the layout's: it costs nothing while no edge is on screen.
    private func watchMissionControl() {
        if missionControlIsOpen() {
            hidden = true
            for (id, panel) in panels where following[id] == nil && !scrolling.contains(id) && !lifted.contains(id) && panel.isVisible && panel.alphaValue == 1 {
                NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; panel.animator().alphaValue = 0 }, completionHandler: { [weak self] in
                    if self?.hidden == true { panel.orderOut(nil) }
                })
            }
        } else if hidden {
            hidden = false
            for panel in panels.values where panel.alphaValue < 1 { NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 } }
            zonesDidChange()
        }
    }

    func zonesDidChange() {
        guard !coordinator.isMoving else { return }   // while windows move those shown stay as they are
        guard !hidden else { return }   // Mission Control is open: `watchMissionControl` brings the edges back
        let current = screensNow()
        var shown = Set<UUID>()
        for stack in coordinator.visibleStacks where !stack.isEmpty {
            guard let front = stack.activeID else { continue }
            if following[stack.id] != nil || scrolling.contains(stack.id) || lifted.contains(stack.id) {   // laid out by its grid, the scroll or the slide until it is over
                shown.insert(stack.id)
                continue
            }
            let zone = screens.flip(stack.rect)
            // A full-screen app has the display: no frames there.
            guard current.contains(where: { $0.desktopNumber != nil && $0.cocoaFrame.contains(CGPoint(x: zone.midX, y: zone.midY)) }) else { continue }
            let panel = panels[stack.id] ?? make(for: stack.id)
            if let host = Self.host(of: panel), host.rootView.zone != stack.rect || host.rootView.follow != nil {
                reshape(panel, host, drawing(of: stack.rect))
            }
            panel.order(.above, relativeTo: Int(front))
            shown.insert(stack.id)
        }
        for id in panels.keys where !shown.contains(id) && following[id] == nil && !scrolling.contains(id) && !lifted.contains(id) { remove(id) }
    }

    private func soon() {
        // The app raises its window a moment later, a slow one later still.
        for delay in [0.02, 0.1] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.zonesDidChange() } }
    }

    /// The panel takes the place of the view's area and the drawing moves within it in the same update: what is on screen does not move.
    private func reshape(_ panel: NSPanel, _ host: NSHostingView<ZoneEdgeView>, _ view: ZoneEdgeView) {
        host.rootView = view
        let frame = screens.flip(view.panel)
        guard panel.frame != frame else { return }
        panel.setFrame(frame, display: true)
        host.layoutSubtreeIfNeeded()
    }

    /// The zone's edge round `zone` (Accessibility coordinates).
    private func drawing(of zone: CGRect) -> ZoneEdgeView {
        ZoneEdgeView(panel: Self.room(round: zone), zone: zone, follow: nil, edges: edges)
    }

    /// An area with room round it for the shadow.
    private static func room(round area: CGRect) -> CGRect { area.insetBy(dx: -CardEdge.margin, dy: -CardEdge.margin) }

    private static func host(of panel: NSPanel) -> NSHostingView<ZoneEdgeView>? { panel.contentView?.subviews.first as? NSHostingView<ZoneEdgeView> }

    private func make(for id: UUID) -> NSPanel {
        // Larger than the zone and reaching under the menu bar, where the system would push a plain panel down.
        let panel = ZoneLauncherPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.level = .normal   // among the windows, so that it can stand just above one of them
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        // The drawing lies in a view of its own: while the layout scrolls it is moved by its container's layer, in the pictures' transaction (`scroll(by:)`).
        let container = NSView()
        container.wantsLayer = true
        let host = NSHostingView(rootView: drawing(of: .zero))
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        panel.contentView = container
        panels[id] = panel
        return panel
    }

    private func remove(_ id: UUID) {
        following[id] = nil
        scrolling.remove(id)
        lifted.remove(id)
        panels.removeValue(forKey: id)?.orderOut(nil)
    }
}
