import AppKit
import PaneFlipCore
import SwiftUI

/// The notices of what was done to the windows (placed in a zone, taken out of one, enlarged) and the one that says the editing of the zone edges is on: one line in a panel of
/// its own, in the middle of the display of the zone, twice the layout's margin at the screen's edges above the Dock (`NoticePlacement`).
final class WindowNotices {
    private let coordinator: StackCoordinator
    private let repository: LayoutRepository
    private let settings: AppSettings
    private let screensNow: () -> [ScreenInfo]
    private let reduceMotion: () -> Bool
    private let model = NoticeModel()
    private let panel: NSPanel
    private let hosting: NSHostingView<NoticeView>
    /// Ends the notice (`show`).
    private var end: DispatchWorkItem?
    /// How long a notice stays.
    private static let time: TimeInterval = 3
    /// A Mission Control is open: the notice is out of sight (it comes back with its time left when it is gone).
    private var covered = false
    /// Whether something keeps notices away (the island is in the way, or Mission Control is open); set by `AppContainer`.
    var isBlocked: () -> Bool = { false }
    /// The button of the editing notice was pressed.
    var onFinishEditing: (() -> Void)?
    /// The Undo button under the editing notice was pressed.
    var onUndoEdit: (() -> Void)?
    /// Where the notice stands now.
    private var display: ScreenInfo?
    private var margin: CGFloat = 0

    init(coordinator: StackCoordinator, repository: LayoutRepository, settings: AppSettings, screensNow: @escaping () -> [ScreenInfo], reduceMotion: @escaping () -> Bool) {
        self.coordinator = coordinator
        self.repository = repository
        self.settings = settings
        self.screensNow = screensNow
        self.reduceMotion = reduceMotion
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        hosting = NSHostingView(rootView: NoticeView(model: model, undo: {}, close: {}, revert: {}))
        // Behind a plain view, so that the window never asks its content for its size again after each pass; the panel is sized in `fit`.
        hosting.sizingOptions = [.intrinsicContentSize]
        let container = NSView(frame: .zero)
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        panel.contentView = container
        self.panel = panel
        hosting.rootView = NoticeView(model: model, undo: { [weak self] in self?.undo() }, close: { [weak self] in self?.hide() }, revert: { [weak self] in self?.onUndoEdit?() })
    }

    /// A window was added to a zone, taken out of one or enlarged: its display shows one line that says so, with a button that undoes it, for a few seconds. Not while a window
    /// is dragged, a zone is being chosen or the editing notice is on.
    func show(_ change: WindowChange) {
        DispatchQueue.main.async { [self] in   // after a drop has closed the island
            guard !covered, !isBlocked(), !(model.editing && model.text != nil), let (screen, layout) = home(of: change.zone) else { return }
            let number = ZoneLabel.text(of: change.zone, in: layout.strip)
            // The name as the card of the window carries it (a window added is in its zone by now).
            let name = change.kind == .removed ? change.title : coordinator.shownName(of: change.window.id) ?? change.title
            let seconds = change.kind == .enlarged ? StackCoordinator.enlargedTime : Self.time
            let format: String
            switch change.kind {
            case .added: format = String(localized: "The window %@ was placed in zone %@.")
            case .removed: format = String(localized: "The window %@ was removed from zone %@.")
            case .enlarged: format = String(localized: "The window %@ in zone %@ was enlarged to fill the screen.")
            }
            place(on: screen, layout: layout) {
                model.editing = false
                model.canRevert = false
                model.closes = change.kind != .enlarged
                model.text = NoticeModel.line(format, name: name, number: number)
            }
            withTransaction(Transaction(animation: nil)) { model.left = 1 }
            DispatchQueue.main.async { [model] in withAnimation(.linear(duration: seconds)) { model.left = 0 } }
            end?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.hide() }
            end = work
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
        }
    }

    /// The editing of the zones' edges is turned on or off: while it is on, the display the pointer is on holds a line that says so, with a button that ends it, and keeps it
    /// (no time runs out).
    func setEditing(_ on: Bool) {
        DispatchQueue.main.async { [self] in
            guard on else { if model.editing { hide() }; return }
            let screens = screensNow()
            guard !isBlocked(), let screen = screens.first(where: { $0.cocoaFrame.contains(NSEvent.mouseLocation) }) ?? screens.first(where: { $0.desktopNumber != nil }) else { return }
            end?.cancel()
            end = nil
            place(on: screen, layout: repository.activeLayout(for: screen.key)) {
                model.editing = true
                model.canRevert = false
                model.closes = false
                model.text = AttributedString(String(localized: "Zone edge editing is on."))
            }
        }
    }

    /// A zone edge was moved (or the moves were all undone): the editing notice gets, or loses, the line that undoes it.
    func setEditUndo(_ on: Bool) {
        DispatchQueue.main.async { [self] in
            guard model.editing, model.text != nil, let screen = display else { return }
            model.canRevert = on
            panel.setFrame(fit(on: screen), display: true)
        }
    }

    /// Whether a notice that can be closed is on.
    var hasClosableNotice: Bool { model.text != nil && model.closes }

    /// Closes the notice of a window (the editing notice stays until the editing is over).
    func dismissWindowNotice() { if !model.editing { hide() } }

    /// Closes the notice when it can be closed (the one of an enlarged window cannot: the window goes back to its zone when its time is up).
    func closeNotice() { if model.closes { hide() } }

    /// Closes the notice whatever it is (the display went away under Mission Control, say).
    func hide() {
        end?.cancel()
        end = nil
        guard model.text != nil else { return }
        guard !covered else { return clear() }
        // Out through the foot of the display (only a fade with Reduce Motion on).
        let gone = display.map { NoticePlacement.belowScreen(panel.frame, of: $0.cocoaFrame) } ?? panel.frame
        move(to: reduceMotion() ? panel.frame : gone, alpha: 0, duration: 0.2) { [weak self] in
            guard let self, panel.alphaValue == 0 else { return }   // not one that came in the meantime
            clear()
        }
    }

    private func clear() {
        panel.orderOut(nil)
        model.text = nil
        model.editing = false
        model.canRevert = false
    }

    private func undo() {
        if model.editing { onFinishEditing?() } else { coordinator.undoLast() }
        hide()
    }

    /// The display whose layout holds the zone, and that layout.
    private func home(of zone: UUID) -> (ScreenInfo, NamedLayout)? {
        for screen in screensNow() where screen.desktopNumber != nil {
            if let layout = repository.activeLayout(for: screen.key), layout.strip.zoneIDs.contains(zone) { return (screen, layout) }
        }
        return nil
    }

    private func place(on screen: ScreenInfo, layout: NamedLayout?, _ change: () -> Void) {
        margin = CGFloat(layout?.edgeMargin(in: settings.values) ?? settings.values.edgeMargin)
        let entering = !panel.isVisible || model.text == nil
        change()
        let frame = fit(on: screen)
        if entering {   // in from the foot of the display (only a fade with Reduce Motion on)
            panel.setFrame(reduceMotion() ? frame : NoticePlacement.belowScreen(frame, of: screen.cocoaFrame), display: true)
            panel.alphaValue = 0
        }
        if !covered { panel.orderFrontRegardless() }
        move(to: frame, alpha: 1, duration: entering ? 0.3 : 0)
    }

    /// Moves the panel and fades it; a zero duration puts it there at once and ends a move still running.
    private func move(to frame: NSRect, alpha: CGFloat, duration: TimeInterval, done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = alpha
        }, completionHandler: done)
    }

    /// A Mission Control (any, a zone's own too) opened or closed.
    func setCovered(_ on: Bool) {
        covered = on
        if on { panel.orderOut(nil) } else if model.text != nil { panel.alphaValue = 1; panel.orderFrontRegardless() }
    }

    /// Sizes the panel to its line and returns the frame where `NoticePlacement` says it stands on the display.
    private func fit(on screen: ScreenInfo) -> NSRect {
        display = screen
        let area = screen.cocoaVisibleFrame
        model.maxWidth = max(area.width - 2 * margin, 1)
        hosting.layoutSubtreeIfNeeded()
        // The panel holds the room for the shadow round the notice; the notice itself stands where `NoticePlacement` says.
        let room = NoticeView.shadowRoom, fitting = hosting.fittingSize
        let inner = NoticePlacement.frame(size: CGSize(width: fitting.width - 2 * room, height: fitting.height - 2 * room), in: area, margin: margin)
        return inner.insetBy(dx: -room, dy: -room)
    }
}
