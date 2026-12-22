import AppKit
@preconcurrency import PaneFlipCore
import SwiftUI

/// The composition root: builds every object once, hands each its collaborators, and wires the few callbacks.
/// Nothing else in the app reaches for a global.
final class AppContainer {
    // Domain
    let settings: AppSettings
    let layoutRepository: LayoutRepository

    // Platform
    let screens: ScreenProviding
    let windows: WindowSystem
    // Services
    let layouts: LayoutService
    let scenes: SceneRepository
    let sceneService: SceneService
    let engine: ZoneEngine
    let editor: EditorController
    let layoutApps: LayoutAppsService
    let launchAtLogin: LaunchAtLoginModel
    let updates: UpdatesModel
    let relauncher: AppRelaunching = WorkspaceAppRelauncher()
    let appCatalog: AppCatalog
    let dockGroups: DockZoneGroupsService
    let settingsNavigation: SettingsNavigation
    let menuBar: MenuBarController
    let notices: WindowNotices
    private let missionControlWatcher: MissionControlWatching

    private let launcher: AppLauncher
    /// Where the windows held go, for the watcher that restores macOS when the app is gone.
    private let homes: () -> [WindowHome]
    /// The system's Mission Control gesture, on while the app runs, for the zone's Mission Control to follow the fingers.
    private let finderDot: FinderDotTeller
    private let gesture: MissionControlGestureControlling = HIDMissionControlGesture()

    init() {
        let documents = UserDefaultsDocumentStore()
        let settings = AppSettings(storage: UserDefaultsSettingsStorage())
        let repository = LayoutRepository(store: documents)
        let scenes = SceneRepository(store: documents)
        let memory = StackMemory(store: documents, scene: scenes.activeScene.id)
        let screens = CGSScreenProvider()
        let windows = AXWindowSystem(screens: screens)
        let apps = WorkspaceAppCatalog()
        let capsLockState = CapsLockKeyState()
        let keys = HardwareKeyState(capsLock: capsLockState)
        let settingsContent = SettingsContentKeeper()

        let coordinator = StackCoordinator(windows: windows, memory: memory, settings: settings, apps: apps)
        let windowManagerDefaults = UserDefaults(suiteName: "com.apple.WindowManager")
        coordinator.placementOnly = { windowManagerDefaults?.bool(forKey: "GloballyEnabled") ?? false }
        let placeQueues = PerAppQueues()
        coordinator.placeQueue = { pid, work in placeQueues.queue(for: pid).async(execute: work) }
        let focusQueue = DispatchQueue(label: "PaneFlip.focus", qos: .userInteractive)
        coordinator.focusQueue = { focusQueue.async(execute: $0) }
        coordinator.glide = WindowGlide(windows: windows, reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
                                        background: { DispatchQueue.global(qos: .userInteractive).async(execute: $0) })
        let availability = WindowAvailability(windows: windows, screens: screens)
        let restorer = WindowRestorer(windows: windows, apps: apps, screens: screens, memory: memory, coordinator: coordinator,
                                      availability: availability, settings: settings)
        // Its own queue: a long look at every app's windows must not hold up the questions about the focus and the windows that come forward.
        let restoreQueue = DispatchQueue(label: "PaneFlip.restore", qos: .userInitiated)
        restorer.background = { restoreQueue.async(execute: $0) }
        let viewport = StripViewport()
        let planner = ZonePlanner(layouts: repository, settings: settings, viewport: viewport)
        let engine = ZoneEngine(planner: planner,
                                coordinator: coordinator, restorer: restorer, screens: screens, windows: windows)
        let loose = LooseWindows(windows: windows, screens: screens, repository: repository, memory: memory, coordinator: coordinator)
        restorer.onRestored = { loose.settle() }
        let layouts = LayoutService(repository: repository, memory: memory, coordinator: coordinator, screens: screens)
        layouts.refresher = engine
        engine.displayHandler = layouts
        let sceneService = SceneService(scenes: scenes, repository: repository, layouts: layouts, memory: memory, coordinator: coordinator, loose: loose, screens: screens,
                                         arrangement: { [settings] in settings.values.deskArrangement })
        engine.sceneHandler = sceneService

        let closedMonitor = ClosedWindowMonitor(coordinator: coordinator, availability: availability, screens: screens)
        let navigation = SettingsNavigation()
        let layoutApps = LayoutAppsService(memory: memory, coordinator: coordinator, apps: apps, refresher: engine, settings: settings, windows: windows)
        layoutApps.scenes = (active: { [scenes] in scenes.activeScene.id }, memory: { [documents] in StackMemory(store: documents, scene: $0) })
        let overlay = SnapZoneOverlay(screens: screens)
        let island = MenuBarIsland(coordinator: coordinator, repository: repository, settings: settings, screens: screens, screensNow: { [unowned engine] in engine.lastScreens }, planner: planner, viewport: viewport,
                                   memory: memory, apps: apps)
        engine.add(presenter: island)
        let notices = WindowNotices(coordinator: coordinator, repository: repository, settings: settings, screensNow: { [unowned engine] in engine.lastScreens },
                                   reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion })
        notices.isBlocked = { [weak island] in island?.keepsNoticesAway ?? false }
        self.notices = notices
        // A Mission Control of any kind takes the notice out of sight the moment it opens, and gives it back the moment it is gone.
        let missionControlWatcher: MissionControlWatching = SkyLightMissionControlWatcher()
        missionControlWatcher.onChange = { [weak notices] in notices?.setCovered($0) }
        notices.setCovered(missionControlWatcher.isOpen)
        self.missionControlWatcher = missionControlWatcher
        let zoneExposer = DockZoneExposer(folder: DockPayloadService.defaultOwnerFile.deletingLastPathComponent())
        let zoneWindows = ZoneMissionControl(coordinator: coordinator, screens: screens, exposer: zoneExposer)
        let zoneCards = PostedZoneCards()   // one: a newer hover of any of its users ends the one before
        let cardChoice = CardChoice(cards: zoneCards, drags: GlobalCardDragWatcher(), screens: screens, isOpen: { zoneWindows.isOpen }, windows: { zoneWindows.windows },
                                    fetch: { [coordinator] in coordinator.fetchToZone($0, then: $1) })
        zoneCards.choosing = { cardChoice.choose(at: $0, then: $1) }
        let layoutMissionControl = LayoutMissionControl(missionControl: zoneWindows, coordinator: coordinator, screens: screens, planner: planner, refresher: engine,
                                                       windows: windows, cards: zoneCards, drags: GlobalCardDragWatcher(),
                                                       gapOf: { [repository, settings] screen in CGFloat(repository.activeLayout(for: screen.key)?.gap(in: settings.values) ?? settings.values.gap) },
                                                       scroll: LayoutCardScroll(cards: zoneCards, slider: zoneCards, metronome: { DisplayLinkMetronome.start(on: $0, $1) }))
        let launchers = ZoneLaunchers(coordinator: coordinator, screens: screens,
                                      launcherZones: { [repository, screens] in screens.screens().reduce(into: Set<UUID>()) { $0.formUnion(repository.activeLayout(for: $1.key)?.launcherZones ?? []) } },
                                      apps: layoutApps, cards: island, catalog: apps, installed: FolderInstalledApps(), ignored: { [settings] in Set(settings.values.ignoredApps) })
        engine.add(presenter: launchers)
        let editor = EditorController(repository: repository, layouts: layouts, screens: screens, settings: settings)
        self.editor = editor
        // The apps of every zone of the layouts in use side by side in the Dock; each with the number its layout shows in it.
        let dockProcess = RunningDockProcess(preload: DockPreloadJob(
            library: Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/PaneFlipDockPreload.dylib"),
            directory: DockPayloadService.defaultOwnerFile.deletingLastPathComponent()))
        let dockGroups = DockZoneGroupsService(memory: memory, zones: { [repository, unowned engine] in
            engine.lastScreens.sorted { $0.cocoaFrame.minX < $1.cocoaFrame.minX }.flatMap { screen in
                let display = String(screen.key.prefix { $0 != "|" })
                guard let strip = repository.activeLayout(for: screen.key)?.strip else { return [(display: String, id: UUID, label: String)]() }
                return strip.zoneIDs.map { (display, $0, ZoneLabel.text(of: $0, in: strip)) }
            }
        }, grouping: DockZoneGrouper(folder: DockPayloadService.defaultOwnerFile.deletingLastPathComponent()),
           displays: { [screens] in Set(screens.screens().map { String($0.key.prefix { $0 != "|" }) }) },
           restartDock: { DispatchQueue.global(qos: .userInitiated).async { dockProcess.restartDock() } },
           place: { [layoutApps] drop, from, to, zones in layoutApps.place(app: drop.bundleID, from: from, to: to, after: drop.after, inZones: zones) },
           add: { [layoutApps] bundle, zone in layoutApps.add(app: bundle, to: zone) },
           remove: { [layoutApps] bundle, zone, zones in layoutApps.remove(app: bundle, in: zone, inZones: zones) },
           send: { [layoutApps] bundle, from, to, zones in layoutApps.move(app: bundle, from: from, to: to, inZones: zones) },
           open: { [zoneWindows] in zoneWindows.toggleReaching(zone: $0) },
           openAll: { layoutMissionControl.toggle() },
           openSettings: SettingsWindowOpener.open,
           editLayout: { [editor] in editor.toggleAtPointer() },
           quit: { NSApp.terminate(nil) },
           selectScene: { [scenes, sceneService] index in
               let all = scenes.scenes
               guard all.indices.contains(index) else { return }
               sceneService.select(id: all[index].id)
           },
           menuItems: { [scenes] in AppMenu.dockItems(scenes: scenes.scenes, active: scenes.activeScene.id) },
           focusedZone: { [coordinator] in coordinator.focusedZoneID },
           zoneSpans: { [planner, unowned engine] display, offset in
               guard let screen = engine.lastScreens.first(where: { String($0.key.prefix { $0 != "|" }) == display }),
                     let (geometry, _) = planner.strip(of: screen, among: engine.lastScreens) else { return [:] }
               let at = offset ?? geometry.clamped(planner.viewport.offset(for: screen.key))
               return geometry.zones(offset: at).reduce(into: [:]) { spans, zone in
                   if let span = DockZoneLights.span(of: zone.rect, in: screen.axVisible) { spans[zone.id] = span }
               }
           },
           zoneColumns: { [planner, unowned engine] display in
               guard let screen = engine.lastScreens.first(where: { String($0.key.prefix { $0 != "|" }) == display }),
                     let (geometry, _) = planner.strip(of: screen, among: engine.lastScreens) else { return [:] }
               let placed = geometry.zones(offset: 0)
               return Dictionary(uniqueKeysWithValues: zip(placed.map(\.id), DockZoneLights.columns(of: placed.map(\.rect))))
           },
           focusedLights: { [settings] in settings.values.dockFocusedZoneLight })
        engine.add(presenter: dockGroups)
        let desk = DeskSpace(screens: screens, arrangement: { [settings] in settings.values.deskArrangement })
        // Asks the mouse how its wheel turns (a smooth wheel in free spin is fingers, in ratchet a wheel); opens nothing until a smooth wheel event asks.
        let wheelModes: WheelModeReading = HIDPPWheelMode()
        launchers.isQuiet = { [weak island, weak zoneWindows, coordinator] in
            island?.isOpen != true && zoneWindows?.isShown != true && !coordinator.isScrolling
        }
        island.staysClosed = { [weak zoneWindows] in zoneWindows?.isShown ?? false }
        island.onCover = { [weak launchers] in launchers?.isCovered = $0 }
        coordinator.onActivity = { [weak zoneWindows] _ in zoneWindows?.prepare() }
        coordinator.deskRect = { desk.rect($0) }
        coordinator.displayOf = { desk.display(of: $0) }
        coordinator.onFocusMoved = { [weak island, weak zoneWindows, weak dockGroups] in island?.focusDidMove(); zoneWindows?.prepare(); dockGroups?.lightsDidChange() }
        zoneWindows.onHeldChanged = { [weak island, layoutMissionControl] in
            island?.checkCover()
            layoutMissionControl.heldChanged()
        }

        settings.onIgnoredAppsChanged = { [weak coordinator, weak engine] in
            coordinator?.releaseIgnoredApps()
            engine?.refreshZones()
        }
        settings.onDockFocusedZoneLightChanged = { [weak dockGroups] in dockGroups?.lightsDidChange() }

        self.settings = settings
        self.layoutRepository = repository
        self.screens = screens
        self.windows = windows
        self.layouts = layouts
        self.scenes = scenes
        self.sceneService = sceneService
        self.engine = engine
        self.layoutApps = layoutApps
        self.appCatalog = apps
        self.dockGroups = dockGroups
        self.settingsNavigation = navigation
        self.launchAtLogin = LaunchAtLoginModel(loginItem: SMAppServiceLoginItem())
        self.updates = UpdatesModel(
            currentVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
            checker: GitHubReleaseChecker(repository: "ffferitkartalll/paneflipapp"), installer: DiskImageUpdateInstaller())
        island.isSuppressed = { [unowned editor] in editor.isShown }
        let menuContent = MenuContent(scenes: scenes, sceneManager: sceneService, editor: editor,
                                                       openSettings: SettingsWindowOpener.open)
        // A menu does not take the app's language by itself: the one the app started with, as the scenes have it.
        let menu = NSHostingMenu(rootView: menuContent.environment(\.locale, Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")))
        let menuBar = MenuBarController(settings: settings, menu: menu)
        self.menuBar = menuBar
        menuBar.onOpenIsland = { [weak island] in island?.openUnderIcon() }
        island.iconFrame = { [weak menuBar] in menuBar?.iconFrame }
        settings.onIslandChanged = { [weak island] in island?.modeDidChange() }
        let snap = SnapDragController(windows: windows, screens: screens, coordinator: coordinator, settings: settings,
                                      keys: keys, overlay: overlay, island: island,
                                      background: { DispatchQueue.global(qos: .userInteractive).async(execute: $0) })
        let resizer = DividerResizer(layouts: layouts, repository: repository, planner: planner, screens: screens, settings: settings, viewport: viewport, keys: keys, capsLock: capsLockState, screensNow: { [unowned engine] in engine.lastScreens },
                                     isBlocked: { [editor] in editor.isShown })
        engine.add(presenter: resizer)
        resizer.onChange = { [weak notices] in notices?.setEditing($0) }
        notices.onFinishEditing = { [weak resizer] in resizer?.finish() }
        island.onEditEdges = { [weak resizer] in resizer?.toggle() }
        notices.onUndoEdit = { [weak resizer] in resizer?.undo() }
        island.onCornerAction = { [editor, layoutMissionControl] action in
            switch action {
            case .editLayout: editor.toggleAtPointer()
            case .gridView: layoutMissionControl.show()
            case .settings: SettingsWindowOpener.open()
            case .quit: NSApp.terminate(nil)
            }
        }
        resizer.onUndoChange = { [weak notices] in notices?.setEditUndo($0) }
        let shortcut: KeyShortcutListening = EventTapKeyShortcut(capsLock: capsLockState) { [settings] in
            let v = settings.values
            var all: [(KeyShortcut, SnapTrigger)] = [(.scroll(.right), v.scrollRightShortcut), (.scroll(.left), v.scrollLeftShortcut), (.undoWindow, v.undoWindowShortcut), (.enlargeWindow, v.enlargeWindowShortcut), (.zoneWindows, v.zoneWindowsShortcut), (.layoutGrid, v.layoutGridShortcut)]
            if notices.hasClosableNotice { all.append((.closeWindowUndoNotice, v.closeWindowUndoNoticeShortcut)) }
            if v.zoneNavigationEnabled {
                all += [(.focusZone(.up), v.zoneUpShortcut), (.focusZone(.left), v.zoneLeftShortcut),
                        (.focusZone(.down), v.zoneDownShortcut), (.focusZone(.right), v.zoneRightShortcut)]
            }
            return all.compactMap { press, trigger in KeyChord(trigger).map { (press, $0) } }
        }
        let capsLock: CapsLockControlling = HIDCapsLockControl()
        let capsLockKey = EventTapCapsLockKey(state: capsLockState, isOn: { [settings] in settings.values.capsLockAsModifier }, toggle: capsLock.toggleLock)
        let placement = ZonePlacement(repository: repository, screens: screens, windows: windows, coordinator: coordinator, island: island,
                                      isBlocked: { [editor] in editor.isShown })
        let deskPointer = DeskPointerRouter(screens: screens, arrangement: { [settings] in settings.values.deskArrangement })
        let pointerCrossing = EventTapPointerCrossing(crossing: { deskPointer.target(from: $0, delta: $1) })
        let placementKeys = EventTapPlacementKeys(capsLock: capsLockState, chord: { [settings] in KeyChord(settings.values.sendToZoneKeys) }, isChoosing: { placement.isChoosing }, canBegin: { placement.canBegin })
        // The arrow keys and Return in the zone's Mission Control; held with a modifier key they stay the shortcuts they are.
        var touching = false
        let layoutSearch = LayoutSearch(layout: layoutMissionControl, source: { [weak island] in island }, screens: screens, cards: zoneCards, dimmer: zoneExposer,
                                        shown: LayoutSearchPanel(islandShape: { [weak island] in island?.restingFrame(on: $0) }),
                                        appName: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? "" },
                                        touching: { touching })
        layoutMissionControl.onOpen = { layoutSearch.begin() }
        layoutMissionControl.onChange = { layoutSearch.refresh() }
        layoutMissionControl.onClose = { layoutSearch.end() }
        layoutMissionControl.onFollow = { [weak island] in island?.follow(on: $0, offset: $1) }
        let searchKeys = EventTapSearchKeys(isListening: { layoutMissionControl.isOpen })
        let cardKeys = ZoneCardKeys(cards: zoneCards, screens: screens, windows: { zoneWindows.windows })
        let cardKeyTap = EventTapPlacementKeys(capsLock: capsLockState, chord: { nil }, isChoosing: { zoneWindows.isOpen }, canBegin: { false },
                                                                          takes: { key, flags in key != .cancel && key != .remove && flags.chordModifiers(capsLockState).isEmpty })
        // The tap asks this for every scroll event (momentum included): a window list each time would stall the main thread, so the answer is kept for a moment.
        var missionControlAsked = (at: Date.distantPast, active: false)
        let missionControl: () -> Bool = { [screens] in
            if Date().timeIntervalSince(missionControlAsked.at) > 0.3 { missionControlAsked = (Date(), screens.isMissionControlActive) }
            return missionControlAsked.active
        }
        // Where a grid may be opened or closed from now: nothing else is being placed, edited or shown, and the pointer is on the zone that has the focus (not on the island).
        let canLeadGrid: () -> Bool = { [coordinator, editor, island] in
            !coordinator.placementOnly() && !editor.isShown && !island.covers(NSEvent.mouseLocation) && !missionControl()
                && zoneWindows.pointedZone != nil
        }
        // The Mission Control of the whole layout needs no zone under the pointer; it is for the whole desk.
        let canLeadLayoutGrid: () -> Bool = { [coordinator, editor, island] in
            !coordinator.placementOnly() && !editor.isShown && !island.covers(NSEvent.mouseLocation) && !missionControl() && !zoneWindows.isShown
        }
        let fingerSwipes = MultitouchSwipes(gain: { [settings] in SystemTrackpadSpeed().scrollGain(multiplier: settings.values.trackpadSpeed) },
                                                       isOn: { [settings, island] in settings.values.trackpadMethod == .threeAndFourFingers && !island.covers(NSEvent.mouseLocation) }, grid: canLeadGrid,
                                                       layoutGrid: canLeadLayoutGrid)
        // A touch readies the zone for the system's gesture before the fingers move (what may have changed since: the editor, the grid).
        fingerSwipes.onTouch = { [weak zoneExposer, weak zoneWindows, layoutMissionControl] in
            zoneExposer?.fingers(down: $0)
            touching = $0
            if $0 { zoneWindows?.prepare() } else { layoutMissionControl.unready() }
        }
        // A fourth finger readies the layout in place of the zone.
        fingerSwipes.onFingers = { [settings, layoutMissionControl] in
            if $0 == 4, settings.values.trackpadMethod == .threeAndFourFingers, canLeadLayoutGrid() { layoutMissionControl.ready() }
        }
        zoneWindows.isAllowed = { [coordinator, editor] in
            !coordinator.placementOnly() && !editor.isShown
        }
        // The wheel button with the keys of the zone held opens the Mission Control of the zone under the pointer; with the keys of the screens' scroll, that of the whole layout.
        let middleClick: MiddleClickListening = EventTapMiddleClick(request: { [settings, keys] in
            let v = settings.values
            let strip = v.stripScrollKeys.isHeld(using: keys), windows = v.windowScrollKeys.isHeld(using: keys)
            // The keys of the one are those of the other and more: the longer wins.
            if strip && (!windows || v.stripScrollKeys.keys.count >= v.windowScrollKeys.keys.count) { return canLeadLayoutGrid() ? .layout : nil }
            guard windows, canLeadGrid() else { return nil }
            return zoneWindows.pointedZone.map { .zone($0) }
        })
        let scrollSwitch: ScrollSwitchListening = EventTapScrollSwitch(gain: { [settings] in SystemTrackpadSpeed().scrollGain(multiplier: settings.values.trackpadSpeed) },
                                                       twoFingers: { [settings] in settings.values.trackpadMethod == .keysAndTwoFingers },
                                                       overIsland: { [coordinator, editor, island] in
            if layoutMissionControl.isOpen { return .strip }   // two fingers with no key held scroll its display, as the wheel does
            // The cheap test first: nearly every scroll event of the system is not over the island.
            guard let target = island.scrollTarget(at: NSEvent.mouseLocation) else { return nil }
            guard !coordinator.placementOnly(), !editor.isShown else { return nil }
            // Asked last, only over the island: it costs a window list, and every scroll event of the system comes through here.
            return missionControl() ? nil : target
        }, fingers: { fingerSwipes.fingers },
                                                       crowded: { [settings] in settings.values.trackpadMethod == .threeAndFourFingers && fingerSwipes.crowded }, grid: { zoneWindows.isOpen || canLeadGrid() },
                                                       // With it open, two fingers down with its keys close it.
                                                       layoutGrid: { [settings, keys] in layoutMissionControl.isOpen ? settings.values.stripScrollKeys.isHeld(using: keys) : canLeadLayoutGrid() }, wheelMode: { wheelModes.mode() }) { [settings, keys, coordinator, editor, island] in
            if layoutMissionControl.isOpen { return .strip }   // the wheel turns the display under the pointer, with no key held
            let v = settings.values
            // With the keys held, nothing is opened or scrolled with the pointer on the island: there the wheel and two fingers with no key held are the layout's.
            guard !coordinator.placementOnly(), !editor.isShown, !island.covers(NSEvent.mouseLocation) else { return nil }
            let strip = v.stripScrollKeys.isHeld(using: keys)
            let windows = v.windowScrollKeys.isHeld(using: keys)
            // The keys of the one are those of the other and more (Command, Option, Control against Option and Control): the longer wins.
            if strip && (!windows || v.stripScrollKeys.keys.count >= v.windowScrollKeys.keys.count) { return missionControl() ? nil : .strip }
            let target: ScrollSwitchTarget? = windows && !island.isOpen ? .zone : nil
            // Asked only once a key is held: it costs a window list. Nothing of ours moves under Mission Control or App Exposé.
            return target != nil && missionControl() && !zoneWindows.isOpen ? nil : target   // the zone's own: two fingers down close it
        }
        let mover = WindowMover(windows: windows, background: { DispatchQueue.global(qos: .userInteractive).async(execute: $0) })
        // The payload goes into the Dock once the app starts (the system's protection is off then). It clears its warps by itself when this process ends (and the watcher then restarts the Dock and WindowManager); a new Dock is found and
        // gets the payload again, a new WindowManager the loader's changes.
        let slideWaiter = DarwinDockSlideWaiter()   // listening before the payload goes in
        let payload = DockPayloadService(installer: ProcessDockPayloadInstaller(), dock: dockProcess,
                                         windowManager: RunningDockProcess(bundleIdentifier: "com.apple.WindowManager"),
                                         owner: DockPayloadOwner(processIdentifier: ProcessInfo.processInfo.processIdentifier,
                                                                 executable: Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? ""),
                                         ownerFile: DockPayloadService.defaultOwnerFile, waitForSlide: { slideWaiter.wait() })
        let warps = DockPayloadWarps()
        // With the payload in the Dock the windows are drawn moved together, in one update of the screen; until it is there (a Dock just restarted) each app moves its own.
        let plainStage = WindowScrollStage(windows: windows)
        let warpStage = warps.map { WarpScrollStage(warps: $0) }
        let stage: ScrollStaging = warpStage.map { FallbackScrollStage(preferred: $0, fallback: plainStage) { payload.isPayloadReady } } ?? plainStage
        let scroller = StripScroller(screens: screens, planner: planner, viewport: viewport,
                                     coordinator: coordinator, mover: mover,
                                     stage: stage,
                                     metronome: { DisplayLinkMetronome.start(on: $0, $1) }, refresher: engine,
                                     reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
                                     isBusy: { coordinator.placementOnly() || editor.isShown || missionControl() || zoneWindows.isShown })
        let scrollSwitchHandler = ScrollSwitchHandler(scroller: scroller, grid: zoneWindows, layoutGrid: layoutMissionControl) { [coordinator, editor] target in
            return !coordinator.placementOnly() && !editor.isShown && (!missionControl() || target == .grid && zoneWindows.isOpen || target == .layoutGrid && layoutMissionControl.isOpen)
        }
        // The frame of the screen in the island's picture, dragged with the mouse, leads the layout as fingers do.
        island.onFrameSwipe = { scrollSwitchHandler.handle($0) }
        let zoneFlash = ZoneFlash(screens: screens, reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion })
        coordinator.flashZone = { zoneFlash.flash($0) }
        coordinator.flashZoneAhead = { zoneFlash.expect($0) }
        coordinator.onWindowChange = { [weak notices] in notices?.show($0) }
        coordinator.onEnlargementEnd = { [weak notices] in notices?.dismissWindowNotice() }
        // The screen that holds most of a zone.
        let screenOf: (CGRect) -> ScreenInfo? = { [screens] rect in
            var best: (screen: ScreenInfo, overlap: CGFloat)?
            for screen in screens.screens() {
                let shared = screen.axVisible.intersection(rect)
                let overlap = shared.isNull ? 0 : shared.width * shared.height
                if overlap > (best?.overlap ?? 0) { best = (screen, overlap) }
            }
            return best?.screen
        }
        coordinator.usableAreaOf = { screenOf($0)?.axVisible }
        let maySlide: () -> Bool = { [weak scroller] in
            payload.isPayloadReady && scroller?.isAtRest == true && !editor.isShown && !missionControl() && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
        coordinator.slide = warps.map { warps in
            ZoneSlide(warps: warps, frames: WarpScrollStage.frames(of:), screen: screenOf, metronome: { DisplayLinkMetronome.start(on: $0, $1) }, isAllowed: maySlide)
        }
        let reopens = SkyLightReopenWatcher(windows: windows)
        finderDot = FinderDotTeller(watcher: reopens)
        let arrivals = ArrivalHolds(holder: DockPayloadArrivals(), reopens: reopens, windows: windows, memory: memory, coordinator: coordinator, settings: settings, restorer: restorer) {
            coordinator.slide != nil && !coordinator.placementOnly() && maySlide()
        } isHidden: { NSRunningApplication(processIdentifier: $0)?.isHidden == true }
        closedMonitor.onGone = { arrivals.left($0, zone: $1) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didUnhideApplicationNotification, object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            MainActor.assumeIsolated { arrivals.unhidden(pid) }
        }
        restorer.onCheck = { arrivals.update() }
        coordinator.edgeMarginOf = { [planner] rect in screenOf(rect).map { planner.spacing(for: $0.key).margin } ?? 0 }
        coordinator.onFocusBeyondTheEdge = { [weak scroller] zone in scroller?.reveal(zone: zone) }
        coordinator.onReachBeyondTheEdge = { [weak scroller] zone, standsAt in scroller?.reveal(zone: zone, standsAt: standsAt) ?? false }
        scroller.onFollow = { [weak island, weak dockGroups] screen, offset in
            island?.follow(on: screen, offset: offset)
            dockGroups?.followScroll(display: String(screen.key.prefix { $0 != "|" }), offset: offset)
        }
        scroller.onGlide = { [weak island, weak dockGroups] screen, from, to in
            island?.glide(on: screen, from: from, to: to)
            dockGroups?.followScroll(display: String(screen.key.prefix { $0 != "|" }), offset: to, glide: true)
        }
        scroller.onRide = { zoneFlash.ride(by: $0, duration: $1) }
        // A zone a shortcut asked for beyond the edge is focused once the scroll is over.
        scroller.onRest = { coordinator.finishFocusBeyondTheEdge() }
        homes = { [coordinator, planner, unowned engine] in
            coordinator.windowHomes(frames: planner.homes(on: engine.lastScreens))
        }
        let focusWatcher = AXFocusWatcher()
        // Nothing of the system is changed or listened to before the gate opens (`Permission`): all of it starts here.
        let launcher = AppLauncher(permissions: SystemPermissions(integrity: CSRSystemIntegrity()), screen: PermissionsWindowController()) { [homes, gesture] in
            let watcher: RestoreWatching = RestoreWatcherLink()   // before anything of the system is changed
            Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in watcher.send(homes()) }
            payload.start()
            // The Dock that runs has read the user's lists: another one, which reads PaneFlip's from the start (the one that runs slides off the screen first).
            payload.restartDockSlidingAway()
            Self.followTrackpadMethod(settings: settings, payload: payload, gesture: gesture, zoneWindows: zoneWindows)
            navigation.isUnlocked = true
            menuBar.install()
            layouts.migrateKeys()
            layouts.prune()   // drop remembered apps whose zone no longer exists in any layout
            settings.onCapsLockChanged = { [settings] in capsLock.remap(settings.values.capsLockAsModifier) }
            engine.start()
            focusWatcher.start { [coordinator] in if !coordinator.isScrolling { coordinator.followFocus() } }
            closedMonitor.start()
            settingsContent.start()
            island.start()
            dockGroups.start()
            snap.start()
            resizer.start()
            scrollSwitch.start(onEvent: scrollSwitchHandler.handle)
            fingerSwipes.start(onEvent: scrollSwitchHandler.handle)
            placementKeys.start(onEvent: placement.handle)
            cardKeyTap.start(onEvent: cardKeys.handle)
            cardChoice.start()
            searchKeys.start(takes: layoutSearch.take)   // after the cards' tap: it hears the keys first
            middleClick.start { request in
                switch request {
                case .zone(let zone): zoneWindows.toggle(zone: zone)
                case .layout: layoutMissionControl.toggle()
                }
            }
            launchers.start()
            pointerCrossing.start()
            capsLock.remap(settings.values.capsLockAsModifier)
            capsLockKey.start()
            shortcut.start { press in
                switch press {
                case .scroll(let edge): scroller.scroll(toward: edge)
                case .focusZone(let direction): coordinator.focusZone(toward: direction)
                case .undoWindow: coordinator.undoLast(); notices.dismissWindowNotice()
                case .closeWindowUndoNotice: notices.closeNotice()
                case .enlargeWindow: coordinator.enlargeFocused()
                case .layoutGrid: layoutMissionControl.toggle()
                case .zoneWindows:
                    zoneWindows.toggle(zone: coordinator.focusedZoneID ?? coordinator.focusedWindowCached().flatMap({ coordinator.stack(containing: $0.id)?.id }))
                }
            }
        }
        engine.onPermissionLost = { [weak launcher] in launcher?.recoverPermissions() }
        self.launcher = launcher
    }

    /// Only the three and four fingers method uses the system's gesture (three fingers up, following the fingers), and only while windows are placed and
    /// WindowManager has the loader's changes; otherwise nothing of it is changed or held back (`ZoneExposing.gesture(zoneOnly:)`), and Mission Control
    /// opens by it as without the app.
    private static func followTrackpadMethod(settings: AppSettings, payload: DockPayloadService, gesture: MissionControlGestureControlling, zoneWindows: ZoneMissionControl) {
        // (everything here lives on the main thread; the closure only hops back to it)
        nonisolated(unsafe) let settings = settings, payload = payload, gesture = gesture
        nonisolated(unsafe) weak let zoneWindows = zoneWindows
        let on = withObservationTracking {
            payload.isZoneAreaReady && settings.values.trackpadMethod == .threeAndFourFingers
        } onChange: {
            DispatchQueue.main.async { if let zoneWindows { followTrackpadMethod(settings: settings, payload: payload, gesture: gesture, zoneWindows: zoneWindows) } }
        }
        // `&&` stops at the first false, so what it did not read is not watched yet: it is read again when what stopped it changes.
        zoneWindows?.canArm = gesture.set(on: on)
    }

    /// Checks the gate, then starts the services (immediately, or once everything is granted).
    func start() { launcher.launch() }
}
