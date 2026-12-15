import AppKit
import PaneFlipCore
import SwiftUI

/// The island in the menu bar of every display: the zones of its layout, those beyond its edges too, with the zone of the window that has the focus lit up.
/// It is as tall as the menu bar; where there is a notch it is not shown until the pointer comes.
final class MenuBarIsland: ZonePresenting, ZoneDropTarget, ZonePicking, ZoneCardSource {

    private let coordinator: StackCoordinator
    private let repository: LayoutRepository
    private let settings: AppSettings
    private let screens: ScreenProviding
    private let screensNow: () -> [ScreenInfo]
    private let planner: ZonePlanner
    private let viewport: StripViewport
    private let memory: StackMemory
    private let apps: AppCatalog
    private var entries: [String: Entry] = [:]
    private var timer: Timer?
    private var ticks = 0
    private var monitor: Any?
    private var localMonitor: Any?
    /// The clicks outside the island, which close it when it is open as a popover (those in other apps' windows, and those in this app's own).
    private var clickMonitor: Any?
    private var localClickMonitor: Any?
    /// How long the island takes to shrink back, with some room.
    private static let shrinkAfter: TimeInterval = 0.7
    /// The one motion of the island and its cards: it eases out and stops, with no spring.
    private static let motion = Animation.easeOut(duration: 0.3)
    private var dragging = false
    /// The button at the corner of the open island's picture was pressed.
    var onEditEdges: (() -> Void)?
    /// A button in the top right corner of the open island was pressed.
    var onCornerAction: ((IslandCornerAction) -> Void)?
    /// The frame of the screen in the open island's picture is dragged to the side: the layout scrolls with it, as it does under fingers (`ScrollSwitchHandler`).
    var onFrameSwipe: ((ScrollSwitchEvent) -> Void)?
    /// The mouse went down on that frame: where, the last place it was seen at, whether it has moved (a click on a zone in it when it comes up in the same place), and how many
    /// points of the layout one point of the pointer is.
    private var framePress: (entry: Entry, from: CGFloat, last: CGFloat, moved: Bool, reach: CGFloat)?
    private var followed: UUID?
    /// The island a zone is being chosen in (see `ZonePicking`): it stays open, with no row of windows, whatever the pointer does.
    private var picking: Entry?
    /// Mission Control or App Exposé is open, or the layout editor is: the islands are out of sight until it is closed.
    private var covered = false
    private var coversOthers = false
    /// Told when the islands go out of sight for that, and when they are back: the launchers go with them. Set by `AppContainer`.
    var onCover: ((Bool) -> Void)?
    /// A window is dragged, a zone is being chosen, or the islands are out of sight (the layout editor): notices stay away.
    var keepsNoticesAway: Bool { covered || dragging || picking != nil }
    /// True while something else owns the screen (the layout editor); set by `AppContainer`.
    var isSuppressed: () -> Bool = { false }
    /// True while the pointer does not open the island (the grid of a zone's windows shows); set by `AppContainer`.
    var staysClosed: () -> Bool = { false }
    /// Where the menu bar icon stands (screen coordinates); set by `AppContainer`.
    var iconFrame: () -> CGRect? = { nil }
    init(coordinator: StackCoordinator, repository: LayoutRepository, settings: AppSettings, screens: ScreenProviding, screensNow: @escaping () -> [ScreenInfo], planner: ZonePlanner, viewport: StripViewport,
         memory: StackMemory, apps: AppCatalog) {
        self.memory = memory
        self.apps = apps
        self.screensNow = screensNow
        self.planner = planner
        self.viewport = viewport
        self.coordinator = coordinator
        self.repository = repository
        self.settings = settings
        self.screens = screens
    }

    func start() {
        // A cheap test of where the pointer is, per move: in other apps' windows (global), and over the island's own shield and PaneFlip's windows (local).
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.hover(at: NSEvent.mouseLocation) }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.hover(at: NSEvent.mouseLocation)
            return event
        }
        let presses: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: presses) { [weak self] event in self?.pressedOutside(event) }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: presses) { [weak self] event in
            // A click on the island itself (its shield) is its own.
            if let self, !entries.values.contains(where: { $0.shield === event.window }) { pressedOutside(event) }
            return event
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            guard let self else { return }
            // The lit zone follows the focus also while windows move (a layout scrolls to a zone beyond the edge): it costs next to nothing, and the zone the
            // focus goes to must not wait for the scroll to be over.
            if followed != coordinator.focusedZoneID { followFocus() }
            // Mission Control is looked for every other tick, and not while windows move: it asks the window server for the windows, which waits for it (several
            // milliseconds on the main thread) and costs the glide a frame.
            ticks += 1
            if ticks % 2 == 0 && !coordinator.isScrolling || covered || coversOthers { checkCover() }
        }
    }

    // MARK: ZonePresenting

    func zonesDidChange() {
        // Not while the layout scrolls: the picture holds the whole strip and does not change, the frame glides over it, and this asks the Dock about the screens.
        // The scroll ends with a change of its own.
        guard !coordinator.isScrolling else { return }
        guard settings.values.placementEnabled else { return removeAll() }
        let current = screensNow()
        for (id, entry) in entries where !current.contains(where: { $0.displayID == id }) {
            entry.panel.orderOut(nil)
            entry.shield.orderOut(nil)
            entries[id] = nil
        }
        for screen in current {
            // A full-screen app has the display: no menu bar, no island.
            guard screen.desktopNumber != nil, let layout = repository.activeLayout(for: screen.key) else { remove(screen.displayID); continue }
            let known = entries[screen.displayID]
            let entry = known ?? makeEntry(for: screen)
            update(entry, screen: screen, layout: layout, among: current)
            if known == nil && !covered { slideIn(entry) }
        }
        followFocus()
    }

    /// Puts the islands out of sight in a Mission Control that is not the zone's own (or while the editor is open), the launchers in every
    /// one; and back once it is gone. Asked on the timer, and at once when the Dock takes a zone or gives it back.
    func checkCover() {
        let missionControl = screens.isMissionControlActive
        let covering = (missionControl && !coordinator.exposesZone) || isSuppressed()   // the zone's own Mission Control keeps it
        if covering != covered { cover(covering) }
        let othersCovered = missionControl || isSuppressed()   // the launchers go in every Mission Control
        if othersCovered != coversOthers { coversOthers = othersCovered; onCover?(othersCovered) }
    }

    private func cover(_ covering: Bool) {
        covered = covering
        for entry in entries.values {
            if covering {
                if entry.hovered { setOpen(false, for: entry) }
                entry.shield.orderOut(nil)
                slideAway(entry) { [weak self, weak entry] in if self?.covered == true { entry?.panel.orderOut(nil) } }
            } else {
                entry.shield.orderFrontRegardless()
                slideIn(entry)
            }
        }
    }

    private static let slideTime: TimeInterval = 0.25
    /// How long a movement of the island takes (`motion`), with some room.
    private static let motionTime: TimeInterval = 0.35

    /// The island goes up out of the screen, fading, and `done` runs when it has gone.
    private func slideAway(_ entry: Entry, done: @escaping () -> Void) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.slideTime
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            entry.panel.animator().setFrame(entry.rest.offsetBy(dx: 0, dy: entry.model.barHeight), display: true)
            entry.panel.animator().alphaValue = 0
        }, completionHandler: done)
    }

    /// The island comes down from above the screen to where it stands, fading in.
    private func slideIn(_ entry: Entry) {
        entry.panel.setFrame(entry.rest.offsetBy(dx: 0, dy: entry.model.barHeight), display: true)
        entry.panel.alphaValue = 0
        entry.panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.slideTime
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            entry.panel.animator().setFrame(entry.rest, display: true)
            entry.panel.animator().alphaValue = 1
        }
    }

    private func update(_ entry: Entry, screen: ScreenInfo, layout: NamedLayout, among all: [ScreenInfo]) {
        let native = NSScreen.screens.first { $0.frame == screen.cocoaFrame }
        let bar = screens.menuBarHeight(of: screen)   // the whole height of the menu bar there
        let margin = MenuBarIslandView.margin
        let height = bar - 2 * margin
        let model = entry.model
        entry.zoneNames = layout.zoneNames
        entry.zones = Set(layout.strip.zoneIDs)
        entry.display = screen.cocoaFrame
        defer { model.cellTexts = entry.zones.reduce(into: [:]) { $0[$1] = entry.zoneNames[$1] ?? entry.numbers[$1] } }
        entry.numbers = Dictionary(uniqueKeysWithValues: layout.strip.zoneIDs.map { ($0, ZoneLabel.text(of: $0, in: layout.strip)) })
        // How far the layout can be scrolled either way: the picture holds the whole strip, whatever the scroll.
        var reach: ClosedRange<CGFloat> = 0 ... 0
        entry.builtOffset = 0
        if let (geometry, _) = planner.strip(of: screen, among: all) {
            let offset = geometry.clamped(viewport.offset(for: screen.key))
            reach = (geometry.range.lowerBound - offset) ... (geometry.range.upperBound - offset)
            entry.builtOffset = offset
        }
        // The frame is the area the zones lie in (not under the menu bar or the Dock), so that the zones fill it to its edges.
        model.glyph = ZoneGlyph(zones: layout.strip.zoneIDs.compactMap { id in coordinator.stacks[id].map { (id, $0.rect) } },
                                screen: screen.axVisible, screenSize: CGSize(width: height * screen.axVisible.width / max(screen.axVisible.height, 1), height: height),
                                grow: CGFloat(layout.gap(in: settings.values)) / 2, screenShifts: reach)
        withTransaction(Transaction(animation: nil)) { model.outlineShift = 0 }   // the glyph stands where the glide ended
        model.barHeight = bar
        model.displayWidth = screen.cocoaFrame.width
        model.restsHidden = !settings.values.islandEnabled
        model.popover = model.restsHidden
        model.notchWidth = model.popover ? 0 : screen.notchWidth   // not at the notch when it is not used as an island
        model.scale = native?.backingScaleFactor ?? 2
        // The open island is as wide as its picture and the room beside it, and must fit the display.
        model.openZoom = model.fitZoom(toDisplayWidth: screen.cocoaFrame.width)
        withTransaction(Transaction(animation: nil)) { model.zoom = model.restingZoom }
        // Tall enough for the island at its largest, with a row of cards under its picture.
        let frame = anchoredFrame(of: entry, tall: ceil(model.tallestOpenHeight + (model.popover ? MenuBarIslandModel.arrowSize.height : 0)))
        entry.rest = frame
        model.arrowX = arrowOffset(of: entry, in: frame)
        if !covered && entry.panel.frame != frame { entry.panel.setFrame(frame, display: true) }
        if !covered { entry.panel.orderFrontRegardless() }
        entry.shrinking?.cancel()
        entry.shield.setFrame(islandFrame(of: entry, open: entry.hovered), display: false)
        if !covered { entry.shield.orderFrontRegardless() }
        #if DEBUG
        showMockNotch(of: entry, on: screen, bar: bar)
        #endif
    }

    #if DEBUG
    /// With a fake notch (see `CGSScreenProvider.fakeNotch`) a black notch is drawn too, to see how the island sits around it.
    private func showMockNotch(of entry: Entry, on screen: ScreenInfo, bar: CGFloat) {
        guard screen.notchWidth > 0, let native = NSScreen.screens.first(where: { $0.frame == screen.cocoaFrame }), CGSScreenProvider.hostsFakeNotch(native) else { return }
        let frame = CGRect(x: screen.cocoaFrame.midX - screen.notchWidth / 2, y: screen.cocoaFrame.maxY - screen.notchHeight, width: screen.notchWidth, height: screen.notchHeight)
        if entry.mockNotch == nil {
            let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .stationary]
            p.contentView = NSHostingView(rootView: UnevenRoundedRectangle(bottomLeadingRadius: IslandRim.radius, bottomTrailingRadius: IslandRim.radius).fill(.black).ignoresSafeArea())
            entry.mockNotch = p
        }
        entry.mockNotch?.setFrame(frame, display: true)
        entry.mockNotch?.orderFrontRegardless()
    }
    #endif

    // MARK: Scrolling

    /// The layout of a screen glides to the layout offset `to` (in step with the pictures on the screen, same curve and time): the frame of the screen
    /// slides along the strip drawn small. One animation, started here; nothing is told per frame. `from`: where it starts (nil: where the frame is).
    /// Offsets are the layout's own, not relative to where a scroll began: the island knows the offset its picture was built at.
    func glide(on screen: ScreenInfo, from: CGFloat?, to: CGFloat) {
        guard let entry = entries[screen.displayID], screen.axVisible.width > 0 else { return }
        showPicture(of: entry)
        let model = entry.model
        let scale = model.glyph.screen.width / screen.axVisible.width
        entry.glides += 1
        let glide = entry.glides
        if let from { withTransaction(Transaction(animation: nil)) { model.outlineShift = (from - entry.builtOffset) * scale } }
        DispatchQueue.main.async {
            guard entry.glides == glide else { return }
            withAnimation(.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.3)) { model.outlineShift = (to - entry.builtOffset) * scale }
        }
    }

    /// The fingers lead the layout: the frame follows them, as the small picture of the scroll on the screen does.
    func follow(on screen: ScreenInfo, offset: CGFloat) {
        guard let entry = entries[screen.displayID], screen.axVisible.width > 0 else { return }
        showPicture(of: entry)
        entry.glides += 1   // a glide that is on its way gives way to the fingers
        let queued = entry.following != nil
        entry.following = offset
        guard !queued else { return }
        // Not inside the handling of the finger event: the events come first.
        DispatchQueue.main.async {
            guard let offset = entry.following else { return }
            entry.following = nil
            withTransaction(Transaction(animation: nil)) { entry.model.outlineShift = (offset - entry.builtOffset) * entry.model.glyph.screen.width / screen.axVisible.width }
        }
    }

    // MARK: What scrolls over the island

    /// What the wheel and two fingers scroll, with no key held, with the pointer on an island, open or at rest: the layout of the screen, over the picture and the
    /// room round it; nothing over the cards of the zone chosen in the picture.
    func scrollTarget(at point: CGPoint) -> ScrollSwitchTarget? {
        // An island that is not used as one has no picture at rest (its frame is a pixel): only its open popover scrolls.
        for entry in entries.values where entry.hovered || !entry.model.restsHidden {
            if islandFrame(of: entry, open: entry.hovered).contains(point) { return .strip }
        }
        return nil
    }

    /// An island is open.
    var isOpen: Bool { entries.values.contains { $0.hovered } }

    /// The pointer is on the island, open or at rest.
    /// Where the closed island stands on a display; nil while it is out of sight.
    func restingFrame(on screen: ScreenInfo) -> CGRect? {
        guard let entry = entries[screen.displayID], !entry.model.isHidden else { return nil }
        return islandFrame(of: entry, open: false)
    }

    func covers(_ point: CGPoint) -> Bool { entries.values.contains { islandFrame(of: $0, open: $0.hovered).contains(point) } }

    /// The focus was moved by a shortcut: the lit zone follows at once, not at the next look.
    func focusDidMove() { followFocus() }

    /// A popover shrinks back into the icon, and `clear` (what it showed goes) runs once it has gone, unless it was opened meanwhile.
    private func shrink(_ entry: Entry, then clear: @escaping () -> Void) {
        withAnimation(Self.motion) { entry.model.scaledDown = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.motionTime) { [weak self, weak entry] in
            guard let self, let entry, entry.model.scaledDown else { return }
            withTransaction(Transaction(animation: nil)) { clear(); entry.model.zoom = entry.model.restingZoom }
            placeShield(of: entry)
        }
    }

    /// The layout scrolls: with the app not used as an island, the picture of the zones shows under the icon, small as the island is at rest, for as long as it does
    /// and a moment after.
    private func showPicture(of entry: Entry) {
        guard entry.model.popover, !entry.hovered, !covered else { return }
        entry.pictureEnd?.cancel()
        if !entry.model.picturing { lay(out: entry) { entry.model.picturing = true; entry.model.contentOpacity = 1 } }
        let work = DispatchWorkItem { [weak self, weak entry] in
            guard let self, let entry, !entry.hovered else { return }
            shrink(entry) { entry.model.picturing = false }
        }
        entry.pictureEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pictureTime, execute: work)
    }

    /// How long the picture stays after the last step of a scroll.
    private static let pictureTime: TimeInterval = 0.8

    /// Lays a change out on the island of `entry` (`change` puts it in the model). Under the menu bar and not open, the popover has it laid out first, as a speck, and then
    /// grows out of the icon: a change laid out as it grows would be animated too.
    private func lay(out entry: Entry, _ change: () -> Void) {
        let popover = entry.model.popover && !entry.hovered
        if popover { anchor(entry) }
        withAnimation(popover ? nil : Self.motion) {
            change()
            entry.model.zoom = entry.model.restingZoom
        }
        placeShield(of: entry)
        if popover { DispatchQueue.main.async { withAnimation(Self.motion) { entry.model.scaledDown = false } } }
    }

    // MARK: Hover

    private func hover(at point: CGPoint) {
        guard !covered else { return }
        for entry in entries.values where entry !== picking {
            let model = entry.model, bar = entry.panel.frame
            let m = MenuBarIslandView.margin
            let hit: Bool
            // Dragging a window, the pointer need not hit the island (or the icon) exactly: three times the height of the menu bar around it (left, right, below).
            let reach = dragging ? 3 * model.barHeight : 0
            if entry.hovered && model.popover {
                // A popover stays open wherever the pointer goes (a click outside it, or on the icon, closes it); while a window is dragged, only while the pointer is
                // on it or near the icon.
                hit = !dragging || islandFrame(of: entry, open: true).contains(point) || isNearIcon(point, in: entry, reach: reach)
            } else if entry.hovered {
                // The block below the bar, and the bar's row above it, which the pointer crosses to get there.
                let size = model.openSize
                hit = point.y >= bar.maxY - size.height && point.y <= bar.maxY && abs(point.x - bar.midX) <= size.width / 2
            } else if model.restsHidden {
                // Not used as an island: a window dragged to the menu bar icon opens the island under it, to be dropped on one of its zones.
                hit = dragging && isNearIcon(point, in: entry, reach: reach)
            } else {
                // The island at rest opens for a click (`press`), not for the pointer: only a window dragged to it opens it.
                let half = model.notchWidth / 2 + model.glyph.size.width / 2 + m
                hit = dragging && point.y >= bar.maxY - model.barHeight - reach && point.y <= bar.maxY && abs(point.x - bar.midX) <= half + reach
            }
            let drop = dragging && hit && entry.hovered ? cell(at: point, in: entry) : nil
            if drop != entry.dropZone { entry.dropZone = drop; entry.model.select(drop ?? focused(in: entry)) }
            guard hit != entry.hovered, !(hit && staysClosed()) else { continue }
            setOpen(hit, for: entry)
        }
        for entry in entries.values {
            let button = buttonHover(at: point, in: entry)
            if button != entry.model.hoveredButton {
                entry.model.hoveredButton = button
                // The shield takes the mouse, so the name of a button that shows only its symbol is its tooltip.
                if case .corner(let action) = button, !entry.model.cornerShowsTitles { entry.shield.contentView?.toolTip = action.title }
                else { entry.shield.contentView?.toolTip = nil }
            }
        }
    }

    /// The button of the island under the pointer, if any (the same tests as a click uses).
    private func buttonHover(at point: CGPoint, in entry: Entry) -> IslandButton? {
        if entry.hovered {
            if let action = cornerAction(at: point, in: entry) { return .corner(action) }
        }
        return nil
    }

    private func setOpen(_ open: Bool, for entry: Entry) {
        // The island grows out of the icon where it is now. If the arrow had to be moved, that is done first and the island grows on the next turn of the
        // run loop: a move that is part of the growing would be animated too, and the island would grow out of the place the arrow was.
        if open, anchor(entry) {
            DispatchQueue.main.async { [weak self, weak entry] in if let self, let entry, !entry.hovered { setOpen(true, for: entry) } }
            return
        }
        entry.hovered = open
        if open { if picking === entry || dragging { entry.model.startChoosing() } else { entry.model.openedByPointer() } }
        if !open { withAnimation(.easeOut(duration: 0.08)) { entry.model.contentOpacity = 0 }; entry.model.hoveredButton = nil }
        withAnimation(Self.motion) {
            entry.model.expanded = open
            entry.model.scaledDown = !open
            if open { entry.model.contentOpacity = 1 }
            entry.model.zoom = entry.model.restingZoom
        }
        placeShield(of: entry)
    }

    /// The panel's frame: centred on its display, or, with the app not used as an island, centred on the menu bar icon (when it is on this display) as far as the display lets the island be.
    private func anchoredFrame(of entry: Entry, tall: CGFloat) -> CGRect {
        let display = entry.display
        var middle = display.midX
        if !settings.values.islandEnabled, let icon = iconMidX(on: display) {
            let half = min(entry.model.openSize.width, display.width - 2 * Self.edgeGap) / 2
            middle = min(max(icon, display.minX + Self.edgeGap + half), display.maxX - Self.edgeGap - half)
        }
        return CGRect(x: middle - display.width / 2, y: display.maxY - entry.model.drop - tall, width: display.width, height: tall)
    }

    /// Puts the panel where it hangs now (what is shown may be wider than the room beside the menu bar icon, and the icon may have moved) and the arrow under the icon.
    /// The arrow is told even when the panel stays where it is (against the edge of the display, as the icon moves along the menu bar).
    /// Whether the arrow was moved.
    @discardableResult
    private func anchor(_ entry: Entry) -> Bool {
        guard !covered, entry.display != .zero else { return false }
        let frame = anchoredFrame(of: entry, tall: entry.rest.height)
        if frame != entry.rest { entry.rest = frame; entry.panel.setFrame(frame, display: true) }
        let arrow = arrowOffset(of: entry, in: frame)
        guard entry.model.arrowX != arrow else { return false }
        withTransaction(Transaction(animation: nil)) { entry.model.arrowX = arrow }
        return true
    }

    /// How far from the edge of the display the island stands when it reaches it, hanging under the menu bar icon.
    private static let edgeGap: CGFloat = 10

    /// Where the arrow stands, from the middle of the panel: under the icon, when the island hangs under it.
    private func arrowOffset(of entry: Entry, in frame: CGRect) -> CGFloat? {
        guard entry.model.popover, let icon = iconMidX(on: entry.display) else { return nil }
        return icon - frame.midX
    }

    /// Where the middle of the menu bar icon stands on a display: where it is, on the display its window is on; on another display as far from its right edge as it is
    /// there (the menu bars of the displays hold the same items, from the right). nil: the icon is not known yet.
    private func iconMidX(on display: CGRect) -> CGFloat? {
        guard let icon = iconFrame(), let home = entries.values.map(\.display).first(where: { $0.contains(CGPoint(x: icon.midX, y: icon.midY)) }) else { return nil }
        return display == home ? icon.midX : display.maxX - (home.maxX - icon.midX)
    }

    /// Whether the point is on the menu bar icon (on the display it is on).
    private func isOnIcon(_ point: CGPoint) -> Bool {
        entries.values.first(where: { $0.display.contains(point) }).map { isNearIcon(point, in: $0, reach: 0) } ?? false
    }

    /// Whether the point is on the menu bar icon of the entry's display, or within `reach` of it.
    private func isNearIcon(_ point: CGPoint, in entry: Entry, reach: CGFloat) -> Bool {
        guard let icon = iconFrame(), entry.display.contains(point), let x = iconMidX(on: entry.display) else { return false }
        return IconReach.contains(point, iconMidX: x, iconWidth: icon.width, displayTop: entry.display.maxY, barHeight: entry.model.barHeight, reach: reach)
    }

    /// A mouse button went down outside the island. On the icon it is the icon's click, which closes the island (or opens it) when the button comes up: closed here,
    /// that click would open it again.
    private func pressedOutside(_ event: NSEvent) {
        if event.type == .leftMouseDown && isOnIcon(NSEvent.mouseLocation) { return }
        closePopovers()
    }

    /// The island open as a popover closes (a click outside it).
    private func closePopovers() {
        for entry in entries.values where entry.hovered && entry.model.popover && picking !== entry { setOpen(false, for: entry) }
    }

    /// What changes in `body` is not animated (not even by an animation modifier of the views): the island is changed over from one use to the other.
    private func withoutAnimation(_ body: () -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction, body)
    }

    /// Opens the island under the menu bar icon, or closes it when it is open; it stays open until then, or until a click outside it.
    func openUnderIcon() {
        // The display the click was on (the icon is on the menu bar of every display), else the one its window is on.
        let home = iconFrame().flatMap { icon in entries.values.first { $0.display.contains(CGPoint(x: icon.midX, y: icon.midY)) } }
        guard !covered, let entry = entries.values.first(where: { $0.display.contains(NSEvent.mouseLocation) }) ?? home else { return }
        setOpen(!entry.hovered, for: entry)
    }

    /// The setting that uses the app as an island changed: every island closes and goes to where it belongs.
    func modeDidChange() {
        for entry in entries.values where entry.hovered { setOpen(false, for: entry) }
        guard !covered else { return withoutAnimation { zonesDidChange() } }
        if settings.values.islandEnabled {
            // Becoming an island: it comes down from the top edge of the screen to its place (the island itself is not scaled or faded meanwhile).
            withoutAnimation { zonesDidChange() }
            entries.values.forEach(slideIn)
        } else {
            // Leaving it: it goes up to the top edge and out of sight, and only then is put where the popover hangs.
            let gone = DispatchGroup()
            for entry in entries.values { gone.enter(); slideAway(entry) { gone.leave() } }
            gone.notify(queue: .main) { [weak self] in
                guard let self else { return }
                entries.values.forEach { $0.panel.alphaValue = 1 }   // the popover is out of sight by its own opacity
                withoutAnimation { self.zonesDidChange() }
            }
        }
    }

    /// Where the island stands, or will stand once it has grown, at the top of its display (screen coordinates): what the shield covers.
    private func islandFrame(of entry: Entry, open: Bool) -> CGRect {
        let model = entry.model, top = entry.panel.frame
        // Out of sight at rest: the shield is one pixel, so that it takes nothing of the menu bar.
        if model.isHidden && !open { return CGRect(x: top.midX, y: top.maxY - 1, width: 1, height: 1) }
        let size = open ? model.openSize : CGSize(width: model.notchWidth + model.glyph.size.width + 2 * MenuBarIslandView.margin, height: model.barHeight)
        return CGRect(x: top.midX - size.width / 2, y: model.shapeTop(of: top) - size.height, width: size.width, height: size.height)
    }

    /// The shield grows with the island at once, so that the island never has the mouse go through it, and shrinks once the island has shrunk.
    private func placeShield(of entry: Entry) {
        entry.shrinking?.cancel()
        entry.shrinking = nil
        anchor(entry)
        let target = islandFrame(of: entry, open: entry.hovered), current = entry.shield.frame
        let covering = current.isEmpty ? target : current.union(target)
        if covering != current { entry.shield.setFrame(covering, display: false) }
        guard covering != target else { return }
        let work = DispatchWorkItem { [weak self, weak entry] in
            guard let self, let entry else { return }
            entry.shield.setFrame(islandFrame(of: entry, open: entry.hovered), display: false)
        }
        entry.shrinking = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.shrinkAfter, execute: work)
    }

    // MARK: The frame of the screen

    /// The mouse went down on the shield: on a button it is pressed; on the frame of the screen in the picture a drag of it begins.
    private func press(at point: CGPoint) {
        framePress = nil
        // A click on the island at rest opens it.
        if !covered, !staysClosed(), let entry = entries.values.first(where: { !$0.hovered && !$0.model.restsHidden && islandFrame(of: $0, open: false).contains(point) }) {
            return setOpen(true, for: entry)
        }
        for entry in entries.values where entry.hovered {
            if let action = cornerAction(at: point, in: entry) {
                onCornerAction?(action)
                if entry.model.popover { setOpen(false, for: entry) }   // a popover is done once a button was used
                // The layout's Mission Control takes the display: the island closes.
                else if action == .gridView { setOpen(false, for: entry) }
                return
            }
        }
        // On the frame of the screen in the picture, a drag moves the layout.
        if let (id, entry) = entries.first(where: { isOnFrame(point, in: $0.value) }), let screen = screensNow().first(where: { $0.displayID == id }), screen.axVisible.width > 0 {
            let model = entry.model
            framePress = (entry, point.x, point.x, false, screen.axVisible.width / (model.glyph.screen.width * model.openZoom))
            return
        }
    }

    /// The frame is dragged: the layout follows the pointer, the frame under it (the picture's units are the layout's, scaled by `reach`). A drag to the right brings the zones
    /// beyond the right edge in, as fingers going to the left do.
    private func drag(to point: CGPoint) {
        guard var press = framePress else { return }
        if !press.moved {
            guard abs(point.x - press.from) >= 4 else { return }
            press.moved = true
            (press.entry.shield.contentView as? IslandShieldView)?.cursor = .closedHand
            onFrameSwipe?(.began(.strip))
        }
        onFrameSwipe?(.moved(-(point.x - press.last) * press.reach, at: ProcessInfo.processInfo.systemUptime))
        press.last = point.x
        framePress = press
    }

    private func release(at point: CGPoint) {
        guard let press = framePress else { return }
        framePress = nil
        guard press.moved else { return }
        (press.entry.shield.contentView as? IslandShieldView)?.cursor = nil
        onFrameSwipe?(.ended)
    }

    /// The button of the top right corner that the point is on.
    private func cornerAction(at point: CGPoint, in entry: Entry) -> IslandCornerAction? {
        let model = entry.model
        guard model.cornerButtonsOpacity > 0.5 else { return nil }
        let frame = islandFrame(of: entry, open: true)
        return IslandCornerAction.allCases.first {
            let centre = model.cornerButtonCentre($0)
            return abs(point.x - (frame.midX + centre.x)) <= model.cornerButtonWidth($0) / 2 + 2 && abs(point.y - (frame.maxY - centre.y)) <= MenuBarIslandModel.cornerHeight / 2 + 2
        }
    }



    /// The cards of a zone in the order of the zone: its windows, and the apps of the zone that are not open, each in its place.
    func allCards(of zone: UUID) -> [IslandWindow] {
        guard let stack = coordinator.stacks[zone] else { return [] }
        let tabs = Dictionary(stack.tabs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let openApps = Set(stack.tabs.map(\.bundleID))
        var cards: [IslandWindow] = [], shown = Set<CGWindowID>(), closed = Set<String>()
        func card(_ tab: ZoneStack.Tab) -> IslandWindow { IslandWindow(windowID: tab.id, bundleID: tab.bundleID, name: tab.displayName.isEmpty ? tab.appName : tab.displayName) }
        for slot in memory.slots(inZone: zone) {
            if let id = slot.windowID, let tab = tabs[id] {
                cards.append(card(tab))
                shown.insert(id)
            } else if !openApps.contains(slot.bundleID), closed.insert(slot.bundleID).inserted {
                cards.append(IslandWindow(windowID: nil, bundleID: slot.bundleID, name: apps.name(bundleID: slot.bundleID) ?? slot.bundleID))
            }
        }
        return cards + stack.tabs.filter { !shown.contains($0.id) }.map(card)   // a window the memory does not know yet stands last
    }

    private func focused(in entry: Entry) -> UUID? { coordinator.focusedZoneID.flatMap { entry.zones.contains($0) ? $0 : nil } }

    /// The zone of the picture under the point, as the open island lays it out: centred, the picture the height of the menu bar from the left, top and bottom.
    private func cell(at point: CGPoint, in entry: Entry) -> UUID? {
        guard entry.hovered else { return nil }
        let spot = pictureSpot(of: point, in: entry)
        return entry.model.glyph.cells.last { coordinator.stacks[$0.id] != nil && $0.rect.contains(spot) }?.id
    }

    /// Where a point of the screen lies in the open island's picture, in the picture's own units.
    private func pictureSpot(of point: CGPoint, in entry: Entry) -> CGPoint {
        let model = entry.model, bar = model.topHeight, frame = entry.panel.frame
        return CGPoint(x: (point.x - (frame.midX - model.glyph.size.width * model.openZoom / 2)) / model.openZoom,
                       y: (model.shapeTop(of: frame) - point.y - bar) / model.openZoom)
    }

    /// Whether the point is on the frame of the screen in the picture of the open island, where it is drawn now (the layout may be scrolled).
    private func isOnFrame(_ point: CGPoint, in entry: Entry) -> Bool {
        guard entry.hovered, islandFrame(of: entry, open: true).contains(point) else { return false }
        return entry.model.glyph.frame(shifted: entry.model.outlineShift).contains(pictureSpot(of: point, in: entry))
    }

    // MARK: ZoneDropTarget

    func dragMoved(to point: CGPoint) {
        dragging = true
        for entry in entries.values where entry.hovered { entry.model.startChoosing() }
        hover(at: point)
    }

    func isOver(_ point: CGPoint) -> Bool {
        hover(at: point)
        return entries.values.contains { $0.hovered }
    }

    func drop(_ window: WindowRef, at point: CGPoint) {
        hover(at: point)
        guard let zone = entries.values.lazy.compactMap({ self.cell(at: point, in: $0) }).first else { return }
        coordinator.snap(window, into: zone)
    }

    func dragEnded() {
        dragging = false
        for entry in entries.values {
            if entry.dropZone != nil { entry.dropZone = nil; entry.model.select(focused(in: entry)) }
            if entry.hovered { setOpen(false, for: entry) }   // the drop is done: the island closes
        }
    }

    // MARK: ZonePicking

    func startPicking(zone: UUID) -> Bool {
        guard !covered, let entry = entries.values.first(where: { $0.zones.contains(zone) }) else { return false }
        picking = entry
        entry.model.pick(zone)
        setOpen(true, for: entry)
        return true
    }

    /// Lights another zone; one of another display's island moves the choice there: this island closes and that one opens.
    func pick(_ zone: UUID) {
        guard let target = entries.values.first(where: { $0.zones.contains(zone) }) else { return }
        if let old = picking, old !== target {
            old.model.endPick()
            picking = target
            setOpen(false, for: old)
            target.model.pick(zone)
            setOpen(true, for: target)
        } else {
            target.model.pick(zone)
        }
    }

    func zone(toward direction: ZoneDirection, from zone: UUID) -> UUID? {
        guard let entry = picking, let own = entry.model.glyph.cells.first(where: { $0.id == zone }) else { return nil }
        func order(_ id: UUID) -> Int { coordinator.stacks[id]?.order ?? 0 }
        let others = entry.model.glyph.cells.filter { coordinator.stacks[$0.id] != nil }.map { (id: $0.id, rect: $0.rect, number: order($0.id)) }
        return ZoneNeighbour.nearest(to: own.rect, number: order(zone), among: others, toward: direction) ?? crossing(from: entry, zone: own, toward: direction)
    }

    /// No zone that way on this display: the zone of the display that lies that way which is entered at the same place along the edge, if there is a display.
    private func crossing(from entry: Entry, zone: ZoneGlyph.Cell, toward direction: ZoneDirection) -> UUID? {
        let displays = entries.values.filter { $0 !== entry }.map { (id: ObjectIdentifier($0), rect: coordinator.deskRect(screens.flip($0.display)), number: 0) }
        guard let id = ZoneNeighbour.nearest(to: coordinator.deskRect(screens.flip(entry.display)), number: 0, among: displays, toward: direction),
              let next = entries.values.first(where: { ObjectIdentifier($0) == id }) else { return nil }
        let along = ZoneCrossing.along(zone.rect, onScreen: zone.isOnScreen, in: entry.model.glyph.screen, going: direction)
        let glyph = next.model.glyph
        let zones = glyph.cells.filter { $0.isOnScreen && coordinator.stacks[$0.id] != nil }.map { (id: $0.id, rect: $0.rect) }
        return ZoneCrossing.entered(going: direction, along: along, among: zones, screen: glyph.screen)
    }

    func stopPicking() {
        guard let entry = picking else { return }
        picking = nil
        entry.model.endPick()
        setOpen(false, for: entry)
    }

    // MARK: Focus


    private func followFocus() {
        let id = coordinator.focusedZoneID
        followed = id
        for entry in entries.values where entry.dropZone == nil { entry.model.select(focused(in: entry)) }
    }

    // MARK: Panels

    /// One panel across the top of the display, clear but for the island; the island grows inside it. The mouse goes through it; the shield, a second panel, takes it.
    private func makeEntry(for screen: ScreenInfo) -> Entry {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary]
        let shield = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        shield.level = .statusBar
        shield.isOpaque = false
        shield.backgroundColor = .clear
        shield.hasShadow = false
        shield.acceptsMouseMovedEvents = true
        shield.collectionBehavior = [.canJoinAllSpaces, .stationary]
        // Not quite clear: the window server lets the mouse through the pixels of a window that are fully clear. A hundredth of black cannot be seen.
        shield.allowsToolTipsWhenApplicationIsInactive = true
        let cover = IslandShieldView(frame: .zero)
        cover.onPress = { [weak self] point in self?.press(at: point) }
        // A right click on the button that edits the layout turns the editing of the zones' edges on.
        cover.onSecondaryPress = { [weak self] point in
            guard let self, let entry = entries.values.first(where: { $0.hovered }), cornerAction(at: point, in: entry) == .editLayout else { return }
            onEditEdges?()
        }
        cover.onDrag = { [weak self] point in self?.drag(to: point) }
        cover.onRelease = { [weak self] point in self?.release(at: point) }
        cover.wantsLayer = true
        cover.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.01).cgColor
        shield.contentView = cover
        let entry = Entry(panel: p, shield: shield)
        let hosting = NSHostingView(rootView: MenuBarIslandView(model: entry.model))
        // The panel is sized here, never by its content: the content changes size with every step of the animation, and a window that asks again for
        // its size after each one never settles (the layout pass runs over and over).
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        // Behind a plain view, so that the window's own layout does not run through the hosting view (it would ask for its size again after each pass).
        let container = NSView(frame: .zero)
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        p.contentView = container
        entries[screen.displayID] = entry
        return entry
    }

    private func remove(_ id: String) {
        guard let entry = entries[id] else { return }
        entry.shrinking?.cancel()
        entry.shield.orderOut(nil)
        entries[id] = nil
        slideAway(entry) { entry.panel.orderOut(nil) }
    }

    private func removeAll() { Array(entries.keys).forEach(remove) }
}
