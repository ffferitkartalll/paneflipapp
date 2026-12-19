# PaneFlip (macOS) — working rules

Paths in this file are relative to `macos/`. Run all `swift` commands from there.

PaneFlip is a native macOS menu-bar app that splits displays/desktops into zones and stacks apps in them.
Read `ARCHITECTURE.md` before changing anything: it is the map (the file-by-file tree is in `ARCHITECTURE-LAYOUT.md`). These rules are mandatory for every change.

## Build and verify

- The Xcode project is generated: after adding, moving or removing a file or changing build settings, run
  `xcodegen generate` in `macos/` (settings live in `project.yml`, never edit the `.xcodeproj` by hand).
- Signing uses a local certificate (`scripts/setup-local-signing.sh`, once per Mac). Never switch
  `CODE_SIGN_IDENTITY` back to ad-hoc `"-"`: it changes every build and macOS re-asks for the permission.
- Verify with `swift test` (Core) and `xcodebuild -project PaneFlip.xcodeproj -scheme PaneFlip
  -destination 'platform=macOS' test` (builds the app, runs the app-layer tests). Both must pass before finishing
  a change. The Release workflow (`.github/workflows/release.yml`) runs the same two on `main` before it publishes; no workflow runs for a pull request.
- Debug builds are what you run; the owner runs the app from Xcode on "My Mac". Releases are made only by `.github/workflows/release.yml`
  (started by hand: push the tag `v<version>` on `main` once the version was raised); do not add other packaging or release scripts.
- Add or update tests for every change in `PaneFlipCore`, and for every change to the rules in `Stacks/`
  (closed/hidden/minimized detection, restore order and matching). App-layer tests live in `Tests/PaneFlipTests`
  and use the fakes in `Tests/PaneFlipTests/Fakes`; a service a test needs must be listed under `PaneFlipTests` in
  `project.yml` (the tests do not launch the app).
- Every call into another app's windows must stay cheap and bounded: the Accessibility calls run on the main thread
  (a time limit is set in `AXWindowSystem.init`), global mouse monitors must not ask another app on every event,
  and timers must not rebuild system window lists when nothing changed.
- Never call `SLSSetWindowTransform` on another app's window, not even to put it back (nor from a debugger): the window server sets such a window to
  the corner of the display when the Dock ends (every quit of the app restarts it), and only a new window clears that. Warps and `SLSMoveWindow` from
  the Dock are safe.
- Keep `ARCHITECTURE.md` and the tree in `ARCHITECTURE-LAYOUT.md` in step when a type is added, moved or removed.

## Architecture (do not bend it)

1. **Two modules, one direction.** `PaneFlip` (app) depends on `PaneFlipCore` (domain), never the reverse.
   Core imports only Foundation/CoreGraphics/Observation — no AppKit, no Accessibility, no SwiftUI.
2. **One type per file**, named after the type, no exceptions: ports, value types, adapters, panels, models, views.
   Extensions get their own file named `Type+Topic.swift`. A type nested in another one (a `private` helper too) stands in its own file named
   `Parent+Name.swift`, an extension of the parent (only `CodingKeys` stays inside its type). Tests: one test case class per file, and its fakes in `Fakes/`.
3. **Ports and adapters.** Anything that touches the system (windows, screens, apps, keys, disk, UserDefaults)
   is a protocol in `Platform/` (or a Core port); the concrete adapter is a separate file. Services depend on
   the protocol only. A protocol never shares a file with its implementation.
4. **No singletons, no globals.** Dependencies come through initializers. `AppContainer` is the only place
   that creates concrete objects and wires them. Do not add `static let shared`.
5. **Single responsibility.** A class has one reason to change. If a type needs "and" to describe it, split it.
   Coordinators coordinate; they do not compute (put pure logic in Core value types or small structs).
6. **Interface segregation.** UI depends on narrow protocols (`LayoutManaging`, `LayoutEditing`), not on services.
7. **Encapsulation.** Domain types expose intent (`remap`, `unbind`, `applyOrder`), not mutable arrays. Prefer
   `private`; widen access only when another file needs it. `public` is for what the app target uses from Core.
8. **Composition over inheritance.** Subclass only to satisfy a framework (`NSPanel`); no hierarchies of our own.
9. **Value types for data.** Layout trees, records, settings values are structs/enums with value semantics.
   Observable state classes use `@Observable`; mark non-UI properties `@ObservationIgnored`.

## User-facing text

- The UI is English. Strings live in `Sources/PaneFlip/Resources/Localizable.xcstrings`; after adding or removing
  a string, build and take the keys the compiler extracted (`*.stringsdata` under the build's `OBJROOT`): the
  catalog must contain exactly those keys.
- **SwiftUI literals** (`Text("…")`, `Label`, `Button`, `Toggle`, `.help`…) need nothing special. Reusable views
  take `LocalizedStringKey`, never `String`, for titles and descriptions.
- **Plain `String` text** uses `String(localized: "…")`. Numbers, sizes and names that come from the system or
  the user use `Text(verbatim:)`.
- **No user-facing text in `PaneFlipCore`.** Core holds stable identifiers; the app maps them to text
  (`SnapTrigger+Title`, `TrackpadMethod+Title`). Default names are made in the app (`LayoutService.addLayout`).
- Use one English word per concept (Layout, Zone, Stack, Island).
- **Languages are data.** The catalog's languages are the app's languages: the General tab's picker lists
  `Bundle.main.localizations` (`AppLanguages`), and the chosen one is applied through `AppleLanguages` at the next
  start. Adding a translation is a change to the catalog
  only; never hard-code a language list. Without a translation for the system language the app is English.

## Where new code goes

| You are adding… | It goes in… |
|---|---|
| Layout or zone math, anything testable without windows | `PaneFlipCore/Layout` or `PaneFlipCore/Stacks` |
| A user setting | `PaneFlipCore/Settings` (`SettingsValues` + `AppSettings`) + storage key in `UserDefaultsSettingsStorage` + a `SettingRow` in the fitting tab pane (`GeneralPane`, `AppsPane`, `LayoutsPane`, `ShortcutsPane`) |
| A new way to read or move windows/screens/apps/keys | a protocol in `Platform/` + adapter file next to it |
| Behaviour that keeps windows and memory in step | `Stacks/` (`StackCoordinator` or a new focused collaborator) |
| Reacting to desktop/display changes, periodic work | `Zones/` (`ZoneEngine` or a new collaborator it owns) |
| Anything drawn in the island | `Island/` (what it shows in `MenuBarIslandModel`, the panels and the mouse in `MenuBarIsland`, the picture in `MenuBarIslandView`) |
| Window-drag behaviour | `Snap/` |
| Layout editor behaviour | `Editor/` (state in `EditorModel`, drawing in `EditorView`) |
| A new required system permission | a case in `Permissions/Permission`; the screen, polling and launch gate pick it up |
| A new user-facing string | the code that shows it + its key in `Resources/Localizable.xcstrings` |
| A new object | construct and wire it in `AppContainer` only |

## Product decisions already made

They are in `DECISIONS.md` and are binding: read the decisions that touch your change before you make it, and keep
the file in step. Do not change user-visible behaviour while refactoring; behaviour changes are made on request only.
