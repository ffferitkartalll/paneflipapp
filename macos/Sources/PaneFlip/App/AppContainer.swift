import AppKit
import PaneFlipCore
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
    /// Whether the Mac's System Integrity Protection is off far enough for a payload to be loaded into the Dock, read at every start. The features that need it are on only then;
    /// with it on (or when the system does not say) the app works as it does for everyone.
    let advancedMode: Bool = {
        #if DEBUG
        // For trying the app as it is with the protection on, on a Mac where it is off: `defaults write <bundle id> debugPretendSIPOn -bool YES`, then start again.
        if UserDefaults.standard.bool(forKey: "debugPretendSIPOn") { return false }
        #endif
        return CSRSystemIntegrity().read()?.allowsDockPayload ?? false
    }()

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
    let activation: ActivationPolicyControlling
    let settingsNavigation: SettingsNavigation
    let menuBar: MenuBarController

    private let launcher: AppLauncher
    private let dockPayload: DockPayloadService?

    init() {
        let documents = UserDefaultsDocumentStore()
        let settings = AppSettings(storage: UserDefaultsSettingsStorage())
        let repository = LayoutRepository(store: documents)
        let scenes = SceneRepository(store: documents)
        let memory = StackMemory(store: documents, scene: scenes.activeScene.id)
        // The ticks of apps to be started were kept by the layouts; they belong to the slots of each scene now.
        for tick in repository.takeStartApps() {
            memory.markStart(tick.apps, inZones: tick.zones)
            for scene in scenes.scenes where scene.id != scenes.activeScene.id { StackMemory(store: documents, scene: scene.id).markStart(tick.apps, inZones: tick.zones) }
        }

        let screens = CGSScreenProvider()
        let windows = AXWindowSystem(screens: screens)
        let apps = WorkspaceAppCatalog()
        let capsLockState = CapsLockKeyState()
        let keys = HardwareKeyState(capsLock: capsLockState)
        let activation = AppKitActivationPolicyController()
        let settingsContent = SettingsContentKeeper()

        let coordinator = StackCoordinator(windows: windows, memory: memory, settings: settings, apps: apps)
        let windowManagerDefaults = UserDefaults(suiteName: "com.apple.WindowManager")
        coordinator.placementOnly = { windowManagerDefaults?.bool(forKey: "GloballyEnabled") ?? false }
        let stagePanels = StagePanels()
        let capture = ScreenCaptureWindowSnapshots()
        // With the payload in the Dock the windows of zones have no shadow of their own: the zones carry the edge and the shadow of the grid's cards, and so do the
        // pictures that slide.
        let windowShadows: CardEdgePictures? = advancedMode ? CardEdgePictures() : nil
        let slideStage = PanelSlideStage(screens: screens, panels: stagePanels)
        // The swaps of the slides (windows brought forward) run one after another, in the order they were asked for.
        let swapQueue = DispatchQueue(label: "PaneFlip.swap", qos: .userInteractive)
        let placeQueues = PerAppQueues()
        coordinator.placeQueue = { pid, work in placeQueues.queue(for: pid).async(execute: work) }
        coordinator.carousel = ZoneCarousel(snapshots: capture, stage: slideStage,
                                            reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
                                            background: { swapQueue.async(execute: $0) })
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
        let glyphImages = GlyphImages(brands: CDNBrandGlyphs(isEnabled: { [weak settings] in settings?.values.fetchBrandIcons ?? false }))
        let navigation = SettingsNavigation()
        let layoutApps = LayoutAppsService(memory: memory, coordinator: coordinator, apps: apps, refresher: engine, glyphImages: glyphImages, settings: settings, windows: windows)
        layoutApps.scenes = (active: { [scenes] in scenes.activeScene.id }, memory: { [documents] in StackMemory(store: documents, scene: $0) })
        let overlay = SnapZoneOverlay(screens: screens)
        let island = MenuBarIsland(lighting: overlay, badging: DockAppBadges(), coordinator: coordinator, repository: repository, settings: settings, screens: screens, screensNow: { [unowned engine] in engine.lastScreens }, planner: planner, viewport: viewport, glyphImages: glyphImages,
                                   memory: memory, apps: apps, openApp: { layoutApps.open(apps: [$0]) }, removeApp: { layoutApps.remove(app: $0, in: $1, inZones: $2) })
        engine.add(presenter: island)
        let notches = ZoneNotches(coordinator: coordinator, settings: settings, screens: screens, screensNow: { [unowned engine] in engine.lastScreens }, source: island)
        engine.add(presenter: notches)
        let frames = windowShadows.map { ZoneFrames(coordinator: coordinator, screens: screens, screensNow: { [unowned engine] in engine.lastScreens }, edges: $0) }
        // The pictures of a zone's windows slide under the zone's own edge (`ZoneFrames.lift`).
        slideStage.onBegin = { [weak frames] zone, panel in frames?.lift(zone: zone, above: panel) }
        slideStage.onEnd = { [weak frames] in frames?.lower(zone: $0) }
        frames.map { engine.add(presenter: $0) }
        let zoneWindows = ZoneWindowsOverlay(coordinator: coordinator, screens: screens, source: island, snapshots: capture, planner: planner,
                                             mover: WindowMover(windows: windows, background: { DispatchQueue.global(qos: .userInteractive).async(execute: $0) }),
                                             refresher: engine,
                                             gapOf: { [repository, settings] screen in CGFloat(repository.activeLayout(for: screen.key)?.gap(in: settings.values) ?? settings.values.gap) })
        engine.add(presenter: zoneWindows)
        let launchers = ZoneLaunchers(coordinator: coordinator, screens: screens,
                                      launcherZones: { [repository, screens] in screens.screens().reduce(into: Set<UUID>()) { $0.formUnion(repository.activeLayout(for: $1.key)?.launcherZones ?? []) } },
                                      apps: layoutApps, cards: island, catalog: apps, installed: FolderInstalledApps(), ignored: { [settings] in Set(settings.values.ignoredApps) })
        engine.add(presenter: launchers)
        notches.onZoneWindows = { [weak zoneWindows] zone in zoneWindows?.show(zone: zone) }
        let desk = DeskSpace(screens: screens, arrangement: { [settings] in settings.values.deskArrangement })
        // Asks the mouse how its wheel turns (a smooth wheel in free spin is fingers, in ratchet a wheel); opens nothing until a smooth wheel event asks.
        let wheelModes: WheelModeReading = HIDPPWheelMode()
        let layoutGrid = LayoutGridOverlay(coordinator: coordinator, screens: screens, source: island, snapshots: capture, planner: planner,
                                           mover: WindowMover(windows: windows, background: { DispatchQueue.global(qos: .userInteractive).async(execute: $0) }),
                                           refresher: engine,
                                           gapOf: { [repository, settings] screen in CGFloat(repository.activeLayout(for: screen.key)?.gap(in: settings.values) ?? settings.values.gap) },
                                           gain: { [settings] in SystemTrackpadSpeed().scrollGain(multiplier: settings.values.trackpadSpeed) },
                                           deskRect: { desk.rect($0) }, wheelMode: { wheelModes.mode() })
        launchers.isQuiet = { [weak island, weak zoneWindows, weak layoutGrid, coordinator] in
            island?.isOpen != true && zoneWindows?.isShown != true && layoutGrid?.isShown != true && !coordinator.isMoving && !coordinator.switchLocked
        }
        // The grids' cards take the zones' edges over (`ZoneFrames`) and give them back.
        zoneWindows.edges = windowShadows
        zoneWindows.onEdgeFollow = { [weak frames] zone, follow in frames?.follow(zone: zone, follow) }
        zoneWindows.onEdgeStop = { [weak frames] in frames?.stopFollowing(zone: $0) }
        layoutGrid.edges = windowShadows
        layoutGrid.onEdgeFollow = { [weak frames] zone, follow in frames?.follow(zone: zone, follow) }
        layoutGrid.onEdgeStop = { [weak frames] in frames?.stopFollowing(zone: $0) }
        layoutGrid.isBlocked = { [weak zoneWindows] in zoneWindows?.isShown ?? false }
        layoutGrid.islandShape = { [weak island] in island?.restingFrame(on: $0) }
        layoutGrid.onGlide = { [weak island] screen, to in island?.glide(on: screen, from: nil, to: to) }
        layoutGrid.onFollow = { [weak island] screen, offset in island?.follow(on: screen, offset: offset) }
        island.staysClosed = { [weak zoneWindows, weak layoutGrid] in zoneWindows?.isShown ?? false || layoutGrid?.isShown ?? false }
        island.badgesWanted = { [weak notches] in notches?.showsCards ?? false }
        island.onCover = { [weak notches, weak launchers] in notches?.isCovered = $0; launchers?.isCovered = $0 }
        island.onBadgesChanged = { [weak notches] in notches?.badgesDidChange() }
        coordinator.onActivity = { [weak island, weak notches] zone in island?.windowsDidChange(); notches?.restack(); notches?.windowsDidChange(in: zone) }
        coordinator.deskRect = { desk.rect($0) }
        coordinator.displayOf = { desk.display(of: $0) }
        coordinator.onFocusMoved = { [weak island, weak notches] in island?.focusDidMove(); notches?.zonesDidChange() }
        let motionEnded = coordinator.onMotionEnded
        var writePayloadWindows: (() -> Void)?   // set once the payload service exists
        coordinator.onMotionEnded = { [weak notches, weak frames, weak coordinator, advancedMode] in
            motionEnded?()
            writePayloadWindows?()   // a window put in a zone is listed for the payload at once, not at its next round
            // The windows moved: their shadows go again at once, and again over the next second, as the apps raise their windows (some late).
            if advancedMode {
                for delay in [0, 0.15, 0.35, 0.6, 1.0] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { DockPayloadService.retag() } }
            }
            if coordinator?.isMoving == false { frames?.zonesDidChange() }
            // The notches were left as they were while the windows moved; put right once nothing moves (a swipe's end comes while its pictures still glide).
            if coordinator?.isMoving == false { notches?.zonesDidChange() }
            // The list of windows the photographs are taken from is read again once the windows are at rest, not in the wait of the next swipe.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { capture.prepare() }
        }
        coordinator.onWindowScrub = { [weak island] zone, fraction in island?.windowsScrubbed(zone: zone, by: fraction) }

        settings.onPlacementChanged = { [weak engine, weak settings] in
            if let settings { engine?.placementChanged(enabled: settings.values.placementEnabled) }
        }
        settings.onIgnoredAppsChanged = { [weak coordinator, weak engine] in
            coordinator?.releaseIgnoredApps()
            engine?.refreshZones()
        }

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
        self.activation = activation
        self.settingsNavigation = navigation
        self.launchAtLogin = LaunchAtLoginModel(loginItem: SMAppServiceLoginItem())
        self.updates = UpdatesModel(
            currentVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
            checker: GitHubReleaseChecker(repository: "ffferitkartalll/paneflipapp"), installer: DiskImageUpdateInstaller())
        let editor = EditorController(repository: repository, layouts: layouts, screens: screens, settings: settings)
        self.editor = editor
        island.isSuppressed = { [unowned editor] in editor.isShown }
        let menuContent = MenuContent(repository: repository, scenes: scenes, sceneManager: sceneService, screens: screens, settings: settings, apps: layoutApps, editor: editor,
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
        snap.onZoneDrag = { [weak notches] zone in notches?.windowDragged(from: zone) }
        let resizer = DividerResizer(layouts: layouts, repository: repository, planner: planner, screens: screens, settings: settings, viewport: viewport, keys: keys, capsLock: capsLockState, screensNow: { [unowned engine] in engine.lastScreens },
                                     isBlocked: { [editor] in editor.isShown })
        engine.add(presenter: resizer)
        resizer.onChange = { [weak island] in island?.setEditingNotice($0) }
        island.onFinishEditing = { [weak resizer] in resizer?.finish() }
        island.onEditEdges = { [weak resizer] in resizer?.toggle() }
        island.onUndoEdit = { [weak resizer] in resizer?.undo() }
        island.onSetStartApp = { [layoutApps] in layoutApps.setStart($2, app: $1, inZones: $0) }
        island.onCornerAction = { [editor, layoutApps, repository, screens, layoutGrid] action in
            switch action {
            case .editLayout: editor.toggleAtPointer()
            case .gridView: layoutGrid.show()
            case .openApps: layoutApps.open(apps: layoutApps.startApps(on: screens, in: repository))
            case .settings: SettingsWindowOpener.open()
            case .quit: NSApp.terminate(nil)
            }
        }
        resizer.onUndoChange = { [weak island] in island?.setEditUndo($0) }
        let shortcut: KeyShortcutListening = EventTapKeyShortcut(capsLock: capsLockState) { [settings] in
            let v = settings.values
            var all: [(KeyShortcut, SnapTrigger)] = [(.cycle(reverse: false), v.nextWindowShortcut), (.cycle(reverse: true), v.previousWindowShortcut),
                                                     (.scroll(.right), v.scrollRightShortcut), (.scroll(.left), v.scrollLeftShortcut), (.undoWindow, v.undoWindowShortcut), (.enlargeWindow, v.enlargeWindowShortcut), (.zoneWindows, v.zoneWindowsShortcut), (.layoutGrid, v.layoutGridShortcut)]
            if island.hasClosableNotice { all.append((.closeWindowUndoNotice, v.closeWindowUndoNoticeShortcut)) }
            if v.zoneNavigationEnabled {
                all += [(.focusZone(.up), v.zoneUpShortcut), (.focusZone(.left), v.zoneLeftShortcut),
                        (.focusZone(.down), v.zoneDownShortcut), (.focusZone(.right), v.zoneRightShortcut)]
            }
            return all.compactMap { press, trigger in KeyChord(trigger).map { (press, $0) } }
        }
        let capsLock: CapsLockControlling = HIDCapsLockControl()
        let capsLockKey = EventTapCapsLockKey(state: capsLockState, isOn: { [settings] in settings.values.capsLockAsModifier }, toggle: capsLock.toggleLock)
        settings.onCapsLockChanged = { [settings] in capsLock.remap(settings.values.capsLockAsModifier) }
        let placement = ZonePlacement(repository: repository, screens: screens, windows: windows, coordinator: coordinator, settings: settings, island: island,
                                      isBlocked: { [editor] in editor.isShown })
        let deskPointer = DeskPointerRouter(screens: screens, arrangement: { [settings] in settings.values.deskArrangement }, isOn: { [settings] in settings.values.placementEnabled })
        let pointerCrossing = EventTapPointerCrossing(crossing: { deskPointer.target(from: $0, delta: $1) })
        let placementKeys = EventTapPlacementKeys(capsLock: capsLockState, chord: { [settings] in KeyChord(settings.values.sendToZoneKeys) }, isChoosing: { placement.isChoosing }, canBegin: { placement.canBegin })
        // The tap asks this for every scroll event (momentum included): a window list each time would stall the main thread, so the answer is kept for a moment.
        var missionControlAsked = (at: Date.distantPast, active: false)
        let missionControl: () -> Bool = { [screens] in
            if Date().timeIntervalSince(missionControlAsked.at) > 0.3 { missionControlAsked = (Date(), screens.isMissionControlActive) }
            return missionControlAsked.active
        }
        // Where a grid may be opened or closed from now: nothing else is being placed, edited or shown, and the pointer is on the zone that has the focus (not on the island).
        let canLeadGrid: () -> Bool = { [settings, coordinator, editor, island] in
            settings.values.placementEnabled && !coordinator.placementOnly() && !editor.isShown && !island.covers(NSEvent.mouseLocation) && !missionControl()
                && !layoutGrid.isShown && zoneWindows.pointedZone != nil
        }
        // The grid of the whole layout needs no zone under the pointer; it is for the whole desk.
        let canLeadLayoutGrid: () -> Bool = { [settings, coordinator, editor, island] in
            settings.values.placementEnabled && !coordinator.placementOnly() && !editor.isShown && !island.covers(NSEvent.mouseLocation) && !missionControl() && !zoneWindows.isShown
        }
        let fingerSwipes = MultitouchSwipes(gain: { [settings] in SystemTrackpadSpeed().scrollGain(multiplier: settings.values.trackpadSpeed) },
                                                       isOn: { [settings, island] in settings.values.trackpadMethod == .threeAndFourFingers && !island.covers(NSEvent.mouseLocation) }, grid: canLeadGrid,
                                                       layoutGrid: canLeadLayoutGrid)
        // The wheel button with the keys of the windows' scroll held opens the grid of the zone under the pointer; with the keys of the screens' scroll, the grid of the whole layout.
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
                                                       overIsland: { [settings, coordinator, editor, island, notches] in
            // The cheap test first: nearly every scroll event of the system is not over the island or a notch.
            let pointer = NSEvent.mouseLocation
            guard let target = island.scrollTarget(at: pointer) ?? notches.scrollTarget(at: pointer) else { return nil }
            let v = settings.values
            guard v.placementEnabled, !coordinator.placementOnly(), !editor.isShown else { return nil }
            // Asked last, only over the island or a notch: it costs a window list, and every scroll event of the system comes through here.
            return missionControl() ? nil : target
        }, fingers: { fingerSwipes.fingers },
                                                       crowded: { [settings] in settings.values.trackpadMethod == .threeAndFourFingers && fingerSwipes.crowded }, grid: canLeadGrid,
                                                       layoutGrid: canLeadLayoutGrid, wheelMode: { wheelModes.mode() }) { [settings, keys, coordinator, editor, island] in
            let v = settings.values
            // With the keys held, nothing is switched or scrolled with the pointer on the island: there the wheel and two fingers with no key held are the layout's.
            guard v.placementEnabled, !coordinator.placementOnly(), !editor.isShown, !island.covers(NSEvent.mouseLocation) else { return nil }
            let strip = v.stripScrollKeys.isHeld(using: keys)
            let windows = v.windowScrollKeys.isHeld(using: keys)
            // The keys of the one are those of the other and more (Command, Option, Control against Option and Control): the longer wins.
            if strip && (!windows || v.stripScrollKeys.keys.count >= v.windowScrollKeys.keys.count) { return missionControl() ? nil : .strip }
            let target: ScrollSwitchTarget? = windows && !island.isOpen ? .windows : nil   // with the island open, windows are switched on it
            // Asked only once a key is held: it costs a window list. Nothing of ours moves under Mission Control or App Exposé.
            return target != nil && missionControl() ? nil : target
        }
        let mover = WindowMover(windows: windows, background: { DispatchQueue.global(qos: .userInteractive).async(execute: $0) })
        let scrollStage = PanelScrollStage(screens: screens, panels: stagePanels)
        // The zones' own edges move with the pictures of the scroll (`ZoneFrames`).
        scrollStage.onBegin = { [weak frames] fronts, screen, panel in frames?.beginScroll(fronts: fronts, screen: screen, above: panel) }
        scrollStage.onShift = { [weak frames] in frames?.scroll(by: $0) }
        scrollStage.onEnd = { [weak frames] in frames?.endScroll() }
        let scroller = StripScroller(screens: screens, planner: planner, viewport: viewport,
                                     settings: settings, coordinator: coordinator, mover: mover, snapshots: capture,
                                     stage: scrollStage,
                                     metronome: DisplayLinkMetronome.start, refresher: engine,
                                     reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
                                     isBusy: { coordinator.placementOnly() || editor.isShown || missionControl() || zoneWindows.isShown || layoutGrid.isShown })
        let scrollSwitchHandler = ScrollSwitchHandler(coordinator: coordinator, scroller: scroller, screens: screens, grid: zoneWindows, layoutGrid: layoutGrid) { [settings, coordinator, editor] target in
            let v = settings.values
            return v.placementEnabled && !coordinator.placementOnly() && !editor.isShown && !missionControl()
        }
        // The frame of the screen in the island's picture, dragged with the mouse, leads the layout as fingers do.
        island.onFrameSwipe = { scrollSwitchHandler.handle($0) }
        coordinator.holdsTheFocus = { NSRunningApplication.current.isActive }   // read off the main thread too: not NSApp
        let zoneFlash = ZoneFlash(screens: screens, reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion })
        coordinator.flashZone = { zoneFlash.flash($0) }
        coordinator.flashZoneAhead = { zoneFlash.expect($0) }
        coordinator.onWindowChange = { [weak island] in island?.showNotice($0) }
        coordinator.onEnlargementEnd = { [weak island] in island?.dismissWindowNotice() }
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
        let scrubbed = coordinator.onWindowScrub
        // A switch of a zone's windows shows in its grown notch, or, with an island open on the row of windows, in that row (the notch stays as it is).
        coordinator.onSwitch = { [weak notches, weak island] zone in if island?.showsWindowsRow != true { notches?.switched(in: zone) } }
        coordinator.onWindowScrub = { [weak notches] zone, fraction in
            scrubbed?(zone, fraction)
            notches?.scrubbed(zone: zone, by: fraction)
        }
        coordinator.edgeMarginOf = { [planner] rect in screenOf(rect).map { planner.spacing(for: $0.key).margin } ?? 0 }
        coordinator.onFocusBeyondTheEdge = { [weak scroller] zone in scroller?.reveal(zone: zone) }
        coordinator.onReachBeyondTheEdge = { [weak scroller] zone, standsAt in scroller?.reveal(zone: zone, standsAt: standsAt) ?? false }
        scroller.onFollow = { [weak island] screen, offset in island?.follow(on: screen, offset: offset) }
        scroller.onGlide = { [weak island] screen, from, to in island?.glide(on: screen, from: from, to: to) }
        scroller.onRide = { zoneFlash.ride(by: $0, duration: $1) }
        // A zone a shortcut asked for beyond the edge is focused once the scroll is over.
        scroller.onRest = {
            coordinator.finishFocusBeyondTheEdge()
            coordinator.onMotionEnded?()
        }
        let launcher = AppLauncher(permissions: SystemPermissions(), screen: PermissionsWindowController(activation: activation)) {
            engine.start()
            closedMonitor.start()
            settingsContent.start()
            island.start()
            snap.start()
            resizer.start()
            scrollSwitch.start(onEvent: scrollSwitchHandler.handle)
            fingerSwipes.start(onEvent: scrollSwitchHandler.handle)
            placementKeys.start(onEvent: placement.handle)
            middleClick.start { request in
                switch request {
                case .zone(let zone): zoneWindows.toggle(zone: zone)
                case .layout: layoutGrid.toggle()
                }
            }
            notches.start()
            frames?.start()
            launchers.start()
            pointerCrossing.start()
            capsLock.remap(settings.values.capsLockAsModifier)
            capsLockKey.start()
            shortcut.start { press in
                switch press {
                case .cycle(let reverse): if !island.isOpen { coordinator.cycleFocusedZone(reverse: reverse) }   // with the island open, windows are switched on it
                case .scroll(let edge): scroller.scroll(toward: edge)
                case .focusZone(let direction): coordinator.focusZone(toward: direction)
                case .undoWindow: coordinator.undoLast(); island.dismissWindowNotice()
                case .closeWindowUndoNotice: island.closeNotice()
                case .enlargeWindow: coordinator.enlargeFocused()
                case .layoutGrid: layoutGrid.toggle()
                case .zoneWindows:
                    guard !layoutGrid.isShown else { return }
                    zoneWindows.toggle(zone: coordinator.focusedZoneID ?? coordinator.focusedWindowCached().flatMap({ coordinator.stack(containing: $0.id)?.id }))
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { slideStage.prepare() }
        }
        engine.onPermissionLost = { [weak launcher] in launcher?.recoverPermissions() }
        self.launcher = launcher

        // The windows of other apps lose their shadows and their one-point outline while the app runs, when the system's protection is off far enough for
        // the payload to be loaded into the Dock. It restores them by itself when this process ends; a new Dock is found and gets the payload again.
        if advancedMode, let executable = Bundle.main.executableURL?.resolvingSymlinksInPath().path {
            dockPayload = DockPayloadService(installer: ProcessDockPayloadInstaller(), dock: RunningDockProcess(),
                                             owner: DockPayloadOwner(processIdentifier: ProcessInfo.processInfo.processIdentifier, executable: executable),
                                             ownerFile: DockPayloadService.defaultOwnerFile,
                                             windowIDs: { memory.boundWindowIDs })
        } else {
            dockPayload = nil
        }
        writePayloadWindows = { [dockPayload] in dockPayload?.writeWindowIDs(force: false) }
    }

    /// Checks permissions, then starts the services (immediately, or once the user has granted them).
    func start() {
        dockPayload?.start()   // needs no permission, so it does not wait for the launcher's gate
        menuBar.install()
        layouts.migrateKeys()
        layouts.prune()   // drop remembered apps whose zone no longer exists in any layout
        launcher.launch()
    }
}
