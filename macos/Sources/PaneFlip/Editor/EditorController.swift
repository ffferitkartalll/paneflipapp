import AppKit
import PaneFlipCore
import SwiftUI

final class EditorController: LayoutEditing {
    private let repository: LayoutRepository
    private let layouts: LayoutManaging
    private let screens: ScreenProviding
    private let settings: AppSettings
    private let dock: DockEditorButtonShowing

    private var panel: NSPanel?
    private var model: EditorModel?
    private var monitor: Any?
    private var activity: [NSObjectProtocol] = []

    init(repository: LayoutRepository, layouts: LayoutManaging, screens: ScreenProviding, settings: AppSettings, dock: DockEditorButtonShowing) {
        self.repository = repository
        self.layouts = layouts
        self.screens = screens
        self.settings = settings
        self.dock = dock
    }

    var isShown: Bool { panel != nil }

    func toggleAtPointer() {
        if isShown { return hide() }
        let all = screens.screens()
        let pointer = screens.pointerCocoa
        guard let screen = all.first(where: { $0.cocoaFrame.contains(pointer) }) ?? all.first else { return }
        let layout = repository.activeLayout(for: screen.key) ?? layouts.addLayout(for: screen.key, preset: .single)
        edit(on: screen, layoutID: layout.id)
    }

    func edit(on screen: ScreenInfo, layoutID: UUID) {
        hide()
        guard let layout = repository.layout(id: layoutID, key: screen.key) else { return }
        let model = EditorModel(
            strip: layout.strip,
            gap: CGFloat(layout.gap(in: settings.values)),
            margin: CGFloat(layout.edgeMargin(in: settings.values)),
            minZoneSize: layout.minZoneSize(in: settings.values),
            defaultZone: layout.fallbackZoneID,
            aspects: layout.zoneAspects,
            launcherZones: layout.launcherZones,
            onApply: { [layouts] model in
                layouts.setSpacing(key: screen.key, id: layoutID, gap: Double(model.gap), edgeMargin: Double(model.margin), minZoneSize: model.minZoneSize)
                // Before the zones: the apps of a screen beyond the edge that was removed go to the default zone chosen now.
                layouts.setDefaultZone(key: screen.key, id: layoutID, to: model.defaultZone)
                layouts.updateLayout(key: screen.key, id: layoutID, strip: model.strip)   // lays the zones out again, with the new spacing
                layouts.setZoneAspects(key: screen.key, id: layoutID, model.aspects)
                layouts.setLauncherZones(key: screen.key, id: layoutID, model.launcherZones)
            },
            onClose: { [weak self] in self?.hide() })

        let frame = screen.cocoaVisibleFrame
        let p = EditorPanel(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        // Under the Dock, whose buttons are the editor's: a Dock that hides itself comes out over the panel.
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        p.backgroundColor = NSColor(light: .windowBackgroundColor, dark: .black)
        p.setFrame(frame, display: true)
        let display = String(screen.key.prefix { $0 != "|" })
        p.contentView = NSHostingView(rootView: EditorView(model: model, area: frame.size, onButtons: { [dock] in dock.show($0, on: display) }))
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        panel = p
        self.model = model

        // The panel is out of sight while another app is active (`hidesOnDeactivate`), and the Dock is that app's again meanwhile.
        activity = [
            NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: nil) { [dock] _ in dock.clear() },
            NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil) { [dock, weak model] _ in
                if let model { dock.show(model.dockButtons, on: display) }
            },
        ]

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .scrollWheel]) { [weak model, weak p] event in
            switch event.type {
            case .flagsChanged: model?.shift = event.modifierFlags.contains(.shift)
            case .keyDown:
                if event.keyCode == 53 { model?.close(); return nil }   // Esc
                // In a popover the keys are its own.
                guard event.window === p, let tool = Self.tool(of: event) else { return event }
                model?.press(tool)
                return nil
            case .scrollWheel:
                // A scroll over a popover of the editor (the list of shapes) is the popover's own: it is a window of its own.
                guard event.window === p else { return event }
                // The glide after the fingers lifted means nothing; two fingers move a screen along, a wheel steps.
                guard event.momentumPhase.isEmpty else { return nil }
                if event.hasPreciseScrollingDeltas {
                    model?.scrolled(horizontal: event.scrollingDeltaX, finished: event.phase.contains(.ended) || event.phase.contains(.cancelled))
                } else {
                    model?.wheel(event.scrollingDeltaY)
                }
                return nil
            default: break
            }
            return event
        }
    }

    /// A button of the editor in the Dock was clicked, by its place in `EditorTool`.
    func press(_ index: Int) {
        guard let model, let panel, let tool = EditorTool(rawValue: index) else { return }
        let pointer = NSEvent.mouseLocation
        model.popoverPlace = CGPoint(x: pointer.x - panel.frame.minX, y: panel.frame.maxY - pointer.y)
        // A click on the Dock leaves the app as it is, but another one may have come forward since: the popover's sliders and the keys need it.
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKey()
        model.press(tool)
    }

    /// Return applies, Command+Z undoes and Shift+Command+Z redoes.
    private static func tool(of event: NSEvent) -> EditorTool? {
        let keys = event.modifierFlags.intersection([.command, .shift, .control, .option])
        if event.keyCode == 36 || event.keyCode == 76 { return keys.isEmpty ? .apply : nil }
        guard event.charactersIgnoringModifiers?.lowercased() == "z" else { return nil }
        return keys == .command ? .undo : keys == [.command, .shift] ? .redo : nil
    }

    private func hide() {
        guard panel != nil else { return }
        dock.clear()
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        activity.forEach(NotificationCenter.default.removeObserver)
        activity = []
        panel?.orderOut(nil)
        panel = nil
        model = nil
    }
}
