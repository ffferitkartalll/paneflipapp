# PaneFlip architecture

## Tests

- `Tests/PaneFlipCoreTests` (`swift test`): the pure domain.
- `Tests/PaneFlipTests` (`xcodebuild … test`): the app-layer rules (closed-window detection, restore order, zone
  hit-testing, the JSON store). They compile the services and their ports, not the app, and use fakes.
- `.github/workflows/release.yml` runs both on the tagged commit of main before it publishes a release (started by pushing the tag `v<version>`); no workflow runs for a pull request.

The build layout (the file-by-file tree) is in [`ARCHITECTURE-LAYOUT.md`](ARCHITECTURE-LAYOUT.md); read the part for the folders you change and keep it in step.

## File conventions

- **One type per file**, named after it. No exceptions: ports, their value types, adapters, panels, models and
  views each have their own file.
- An abstraction is never in the file of its implementation, so reading a consumer leads to the protocol,
  not to the concrete class.
- Folders group a layer's types by feature; an adapter sits next to the port it implements.
- Core exposes only what the app needs; helpers such as `LayoutNode.build` stay internal.

## Responsibilities

| Type | Single job |
|---|---|
| `LayoutRepository` | Store layouts per display (shared by its desktops) and which one each desktop uses. Knows nothing about windows. |
| `StripLayout` / `StripGeometry` | A screen's layout with the zones (`Overflow`) beyond its left and right edges as one strip; where each zone stands for a scroll offset, how far the screen may scroll and where a scroll comes to rest: at the screen's own layout and at the far edge of each area, from one screen to the next. Every screen of the strip (its own and each area) has the edge margin on all four sides, and neighbouring screens show the larger of the zone gap and one margin between their zones (the margins overlap, they do not add); the scroll skips what lies between them, so a screen in view always fills the display (`StripGeometry.rests`, `screenGap`; `StripLayout.areaRests` is the same in screen widths, which the layout editor's view rests at). Pure arithmetic. `Parking` tells where a window waits when its zone is out of sight (one pixel on the display, at a side with no display beside it). |
| `StripScroller` / `StripViewport` | A scroll (the shortcut, the wheel or two fingers) moves the screen along its strip: the windows in front glide themselves, together (moved, or drawn moved, by the Dock payload, `WarpScrollStage`, while the Dock holds the payload; else moved by each app, `WindowScrollStage`), once for each refresh of that display, a zone out of view leaving its window at the display's edge, while the windows behind the front ones wait at the edge as they always do (`PlannedZone.waiting`); they glide on to the nearest rest position and the windows are put where they belong. A press while a scroll runs gives it a new aim (the next rest position, or back); fingers or a press that come while it lands (its windows being put in place, its pictures about to give way) take it over: the pictures stay, the windows are parked again and the new scroll goes on from where it came to rest (without pictures, a press waits for the landing, three at most). Fingers (four) that come down while a scroll glides take it over where it is, whatever started it (keys, wheel, earlier fingers). Pictures taken in earlier scrolls stand in at once. A screen with no window in any zone has nothing to photograph or park: the scroll still glides (or follows the fingers), and the layout goes there when it ends. The viewport remembers each screen's offset for `ZonePlanner`. |
| `WindowMover` | Writes the positions of many windows off the main thread, one app at a time, latest wanted place only; at a waiting place on the left it is the window's right edge that is put in its place. |
| `StackMemory` | Remember which app belongs to which zone, in the user's order. Knows nothing about windows. |
| `StackCoordinator` | Keep live stacks and memory in step with real windows (snap, select, release). Keeps the last few `WindowChange`s (a window added to a zone, taken out of one, or enlarged for 15 seconds by `enlargeFocused`) for `undoLast`; `onWindowChange` tells the notice, which shows the line with the Undo button. |
| `WindowGlide` | Move a window the user just dropped from where it is to its zone in a short ease-out glide (steps follow the clock, one every 1⁄60 s, off the main thread, the last one exact; no glide with Reduce Motion). |
| `ZoneSlide` | Another window comes to the front of a zone (the front one closed, or the Dock or Command+Tab brought one forward): the leaving window slides to its waiting place while the coming one slides in from its own, drawn by the Dock payload (`WindowWarping`) and landed there; at once with Reduce Motion, without the payload, without a waiting place, during a scroll or Mission Control; windows it lets go or that did not land are placed the ordinary way |
| `ArrivalHolds` | Tells the payload where each app's new windows wait, and takes a held window into its zone at once: it is sized and placed while still drawn at the edge, then `ZoneSlide` slides it in; the same conditions as the slide, else nothing is held. A minimized window is put where its zone is now while it is out of it, so the Dock grows it there |
| `UpdatesModel` | Ask, when the user presses the button, whether a newer release exists and install it when the user asks. Nothing is checked on its own. |
| `WindowRestorer` | Put running windows in the zone their app belongs in: remembered ones in their slots, every other window of the app next to them. |
| `ClosedWindowMonitor` / `WindowAvailability` | Notice closed, hidden or minimized windows. The system window list is read off the main thread, one read at a time; the answer is dropped if windows moved or the stacks changed meanwhile. |
| `ZonePlanner` | Compute which zones exist and where, for each screen's scroll: in view, or waiting beyond a display's edge. |
| `ZoneEngine` | Re-layout on desktop/display changes and run housekeeping; when the gap or the margin changes it moves the view that rested at a screen of a strip to where that screen now rests. |
| `LayoutService` | Apply layout edits and carry their consequences to windows and memory. |
| `SceneService` | Put a scene's layouts on the displays; move the windows of an unplugged display and bring them back. |
| `LayoutAppsService` | Edits which app belongs in which zone of a layout, and in what order of cards; lets the restorer place the windows. |
| `SnapDragController` | Window drag + trigger key → snap. |
| `ZoneLighting` | Port: lights the zones of every screen (and one of them) while a window is on its way to a zone; `SnapZoneOverlay` is its adapter. |
| `DockZoneLights` | The lights of the Dock's zone groups: the app's accent in both Dock looks, per zone, the part of it in view (fractions of its width), whether it is focused and its column (zones one above the other share one); the text of the payload's `lights` file. |
| `DockEditorButton` | A button of the layout editor as the Dock shows it (its code, symbol, name and whether it can be clicked), or a separator; the text of the payload's `editor` file, which is there only while the editor is in sight: the payload then shrinks every tile of that display's bar to nothing and stands these on tiles of its own (`arrangeEditor`), without touching the Dock's list. A click comes back through the `open` file as `DockZoneGroups.editorTool` less the button's place in `EditorTool`. |
| `DockPayloadService` | (`restartDockSlidingAway`: restarts the Dock the payload went into once the payload says it has slid off the screen, `DarwinDockSlideWaiter`, also used by the restore watcher) Put the payload in the Dock while the app runs, and again after every restart of the Dock or of WindowManager (a Dock the app restarted gets it from `PaneFlipDockPreload` as it stands, which the installer waits for before it runs its helper); say whether the Dock holds it (`isPayloadReady`); try again when a try fails, and after ten in a row have the app quit with a notice (`fail`, also for what the payload says through `DarwinDockFailure`; `QuitNotice`); the payload clears its warps itself when the app ends, and `RestoreWatcher` restarts both processes. |
| `AppContainer` | Build everything once and wire it. No globals anywhere else. |

## Principles in practice

- **Single responsibility:** the old 500-line `WindowManager` is split as above.
- **Dependency inversion:** services depend on `WindowSystem`, `ScreenProviding`, `AppCatalog`, `DocumentStore`,
  `SettingsStorage`, `KeyStateProviding` protocols; only `AppContainer` names the concrete adapters.
- **Interface segregation:** UI sees `LayoutManaging`, `LayoutEditing` and `LayoutAppsEditing`, not the services behind them;
  collaborators that only need a re-layout see `ZoneRefreshing`.
- **Open/closed:** a new presenter conforms to `ZonePresenting` and is added to the engine; a different window
  backend is another `WindowSystem`.
- **Encapsulation:** domain types expose intent (`remap`, `unbind`, `forget`, `assign`, `moveSlot`), not their arrays.
- **Composition over inheritance:** no class hierarchies; behaviour is assembled from small collaborators.

## Stage Manager

With Stage Manager on, the window server decides which windows are shown, so the app does one thing: a window dropped into a
zone is sized and placed by it (with the glide). Everything else is off: `StackCoordinator.placementOnly` makes `snap` return
after the placement and stops `unsnap`, the shortcut, title and focus following and re-framing of held windows; and `ClosedWindowMonitor` and `WindowRestorer` do nothing. The settings, layouts and remembered apps are the same in
both modes, and nothing remembered is read or changed while it is on.

## Motion and periodic work

- `StackCoordinator.isMoving` is true while a layout scrolls, a zone's windows slide or the fingers lead them. Every periodic job that asks other
  apps' windows or lists windows (`ZoneEngine.tick`, `ClosedWindowMonitor`, `StripScroller.warm`) does nothing while
  it is true; skipped ticks are not queued, the next one catches up.
- One master per animation: the strip glide is driven by the `StripScroller` frame, and the Dock's bands are told from the same call.
- The app needs the Accessibility permission only, never Screen Recording: no pictures of windows are taken (scrolling moves the windows themselves), and what is read of other apps' windows is
  what the window list gives without it (owner, layer, bounds, whether on screen), the window server's ordered-in state, Accessibility and `NSRunningApplication`. No window names, no window tags.
  A window's closed state is `ClosedWindowState` (ordered out, its app not hidden, the window not minimized).
