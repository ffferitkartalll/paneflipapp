<p align="center">
  <img src="docs/banner.jpg" width="100%" alt="PaneFlip: zones for your Mac, stacked apps, every zone in your Dock">
</p>

<h3 align="center">Split your displays into zones. Drop apps into them.<br>See a zone's windows in Mission Control.</h3>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/ffferitkartalll/paneflipapp?color=4c1" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-26%20%7C%2027-4c1" alt="macOS 26 and 27">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-4c1" alt="MIT license"></a>
</p>

<p align="center">
  <a href="#install-a-release">Install</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#features">Features</a> ·
  <a href="#shortcuts">Shortcuts</a> ·
  <a href="#macos-build-it-yourself">Build</a> ·
  <a href="#translations">Translations</a> ·
  <a href="https://ffferitkartalll.github.io/paneflipapp/">Website</a>
</p>

PaneFlip is a native macOS app (Swift, SwiftUI, Liquid Glass). It lays your screens out in zones that you draw,
puts each app where it belongs, and lets several apps share one zone: Mission Control for that zone shows them. Your layouts and settings stay on your Mac, and the app is free and open source.

## How it works

1. **Snap.** Drag a window while you hold <kbd>⌃</kbd><kbd>⌥</kbd>: the zones light up. Let go over one and the window
   slides in and fills it. Apps you put in a zone are remembered, and come back to it when they reopen.
2. **Stack.** Put more apps in the same zone and they stack. Press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⇥</kbd> and Mission Control shows only
   that zone's windows, inside the zone.
3. **Go beyond the screen.** A layout can go on past the edges of the display, as many screens as you like. Press
   <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>←</kbd> / <kbd>→</kbd>, scroll with those keys held, or swipe, and the whole
   layout slides over.

## Features

**Layouts and the editor**
- Draw a layout in the editor: click to split a zone (hold <kbd>⇧</kbd> to split it across), drag a line to resize (it sticks at
  ¼, ⅓, ½, ⅔ and ¾), double-click a handle to remove the line, drag a zone onto its neighbour to merge them. Undo and redo.
- **Grid** makes a grid of equal zones: move the Rows and Columns sliders and watch it, then Apply. Or start from a common
  shape that suits the display, or from a blank layout.
- **Spacing** sets, for each layout, the gap between the zones, the margin at the screen's edges and the smallest a zone may be.
  Zones of equal shares are equally large, with a gap or without.
- Keep a zone at an aspect ratio (1:1, 4:3, 3:2, 16:10, 16:9, 21:9, or standing up): when a line moves, the zone's other lines
  move with it, in the editor and on the desktop.
- Star a default zone, name your layouts, duplicate, export and import a layout.
- Make a zone an app launcher: while it is empty, point at it and click an app to open it there.
- A layout belongs to a display. Every desktop of a display can use a layout of its own.
- Move the lines between the zones on the desktop itself: press <kbd>⌃</kbd><kbd>⌥</kbd> twice quickly, drag a handle, then
  Done or <kbd>esc</kbd>.

**Putting windows in zones**
- Hold <kbd>⌃</kbd><kbd>⌥</kbd> while you drag a window, and let go over a zone.
- A window dragged out of its zone glides back to the size it had before.
- Undo the last action on a window with <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌫</kbd>: a notice says what happened, with an Undo
  button, for three seconds. <kbd>⌃</kbd><kbd>⌥</kbd><kbd>esc</kbd> closes the message.
- Apps you never want in a zone go on the list of ignored apps.

**Scenes**
- A scene sets the layout of each display and remembers its own windows. Choose a layout for each display in
  `Settings ▸ Scenes`.
- Right-click the PaneFlip button in the Dock and choose another scene: the layouts change, and its windows go to their
  zones.
- Each scene can say which zone the windows of an unplugged display go to.

**Stacks**
- Mission Control for one zone: <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⇥</kbd>, the wheel button or two fingers up with <kbd>⌃</kbd><kbd>⌥</kbd>
  held, or three fingers up, over the zone.
- Move the focus to the zone above, on the left, below or on the right with <kbd>⌃</kbd><kbd>⌥</kbd><kbd>I</kbd> / <kbd>J</kbd> /
  <kbd>K</kbd> / <kbd>L</kbd>, on to the next display too.
- Enlarge the focused window to the whole screen for fifteen seconds with <kbd>⌃</kbd><kbd>⌥</kbd><kbd>↩</kbd>;
  it goes back to its zone when the time is up.
- Click a zone's number in the Dock for its windows in Mission Control, inside the zone.

**Mission Control for the whole layout**
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>⇥</kbd>, or the 0 in the Dock, lays out the windows of every zone on every
  display, each inside its own zone.
- Type to search them by title and app, in the search field just above the Dock; <kbd>⇥</kbd> goes to the next match and
  <kbd>↩</kbd> opens it.
- Scroll to reach the screens beyond the edges, and drop a window on another zone to move it there.

**The Dock**
- The Dock shows your apps by zone, on every display: a number and a line for each zone, then its apps. A light band
  lies behind the zones in view, and the zone with the focus is lit in the app's colour.
- Drag an icon onto a zone's group and its windows go to that zone; drag it out and they leave it.
- Right-click an app to add it to a zone, send it to another one or remove it from its zone.
- A zone with closed apps has a small arrow button: a click hides their icons, so the Dock stays short, and another shows them
  again. `Settings ▸ Dock` can hide them at every start.
- The PaneFlip button at the left end opens Settings; right-click it for the scenes, Edit Layout and Quit. System
  Settings has a button at the right end.
- Your own Dock is not changed: it comes back when you quit PaneFlip.

**Screens beyond the screen**
- Any number of screens beyond each edge, one after the other, reached with the shortcuts, with the wheel or two fingers with the keys held,
  or on the trackpad, by your choice: two fingers with the keys held, or four fingers. Over a Dock, the wheel or two fingers do it with no key held.
  The layout comes to rest at each screen. A window that gets the focus there brings its screen into view.

**Everywhere**
- Several displays and desktops. Set where the displays stand on your desk, and the moves and the pointer go from one to the
  next as they stand. Unplug a display and its windows spread over the others; plug it in and they go back to their zones.
- Closed, hidden and minimized windows leave their zone and return when they do.
- Caps Lock can be a modifier key: every shortcut then has a one-key version on <kbd>⇪</kbd>.
- Launch at login, updates from inside the app or with Homebrew, 47 languages.

## Shortcuts

Every shortcut can be changed in `Settings ▸ Shortcuts`. With Caps Lock as a modifier key (a setting there) the standard
ones are built on <kbd>⇪</kbd> instead.

| | Default | With Caps Lock |
|---|---|---|
| Put a window in a zone | hold <kbd>⌃</kbd><kbd>⌥</kbd> while dragging | hold <kbd>⇪</kbd> while dragging |
| See a zone's windows | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⇥</kbd>, or the wheel button with <kbd>⌃</kbd><kbd>⌥</kbd> held | <kbd>⇪</kbd><kbd>⇥</kbd> |
| See the windows of the whole layout | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>⇥</kbd>, or the wheel button with <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd> held | <kbd>⇪</kbd><kbd>⇧</kbd><kbd>⇥</kbd> |
| Enlarge the focused window for 15 seconds | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>↩</kbd> | <kbd>⇪</kbd><kbd>↩</kbd> |
| Move the focus to the zone above / left / below / right | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>I</kbd> / <kbd>J</kbd> / <kbd>K</kbd> / <kbd>L</kbd> | <kbd>⇪</kbd><kbd>I</kbd> / <kbd>J</kbd> / <kbd>K</kbd> / <kbd>L</kbd> |
| Undo the last window action | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌫</kbd> | <kbd>⇪</kbd><kbd>⌫</kbd> |
| Close the undo message | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>esc</kbd> | <kbd>⇪</kbd><kbd>esc</kbd> |
| Scroll to the screen beyond the right / left edge | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>→</kbd> / <kbd>←</kbd> | <kbd>⇪</kbd><kbd>⇧</kbd><kbd>→</kbd> / <kbd>←</kbd> |
| Slide to the screens beyond the edges | hold <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd> and scroll | hold <kbd>⇪</kbd><kbd>⇧</kbd> and scroll |
| Move the lines between the zones | press <kbd>⌃</kbd><kbd>⌥</kbd> twice quickly | press <kbd>⇪</kbd> twice quickly |

On the trackpad (`Settings ▸ Moving`): two fingers with the keys held, or, with no keys, three fingers up for a zone's windows
and four for the screens beyond the edges and the whole layout.

## Requirements

- macOS 26 (26.0 to 26.7.5) or macOS 27 (27.0, 27.0.1, 27.2, 27.2.1, 27.3 or 27.3.1) on a Mac with Apple silicon, except the
  M6 chips. PaneFlip changes the Dock and WindowManager of the macOS versions it was made for, and does not start on any
  other. macOS runs another build of the two on the M6 chips: PaneFlip does not start there yet.
- **System Integrity Protection off.** PaneFlip does not start while it is on. It loads code of its own into the Dock and
  WindowManager, which macOS allows only then. Turning it off lowers the protection of your whole Mac, so do it only if you
  accept that:
  1. Restart into macOS Recovery (hold the power button), open `Utilities ▸ Terminal`, run `csrutil disable`, restart.
  2. In Terminal run `sudo nvram boot-args=-arm64e_preview_abi` and restart again.

## Install a release

### From a download

Download the `.dmg` of the latest [release](../../releases), open it and drag PaneFlip into Applications. The app is
signed with a certificate of its own, not an Apple developer one, so macOS does not recognise it: the first time, open
it, then choose `System Settings ▸ Privacy & Security ▸ Open Anyway`. The first launch asks for the Accessibility
permission, and the app starts only with [System Integrity Protection off](#requirements).

Or take the quarantine mark off in Terminal instead:

```bash
xattr -dr com.apple.quarantine /Applications/PaneFlip.app
```

### With Homebrew

Install it with [Homebrew](https://brew.sh):

```bash
brew install --cask ffferitkartalll/tap/paneflipapp
```

Homebrew removes the quarantine mark, so the first-open step above is not needed. `Settings ▸ Updates` tells you when a
newer release exists and how to get it.

## Permissions

Besides the [requirements](#requirements), PaneFlip asks for one permission on the first launch, and tells you why:

- **Accessibility**, to see the windows of other apps and move them into zones.

macOS also asks for your password after you log in and PaneFlip starts, in a window titled "Developer Tools Access". It asks
because PaneFlip loads its code into the Dock and WindowManager. Without the password PaneFlip cannot work and quits.
Turning on developer mode (`DevToolsSecurity -enable`) does not stop the question.

## macOS (build it yourself)

Requires macOS 26 or 27, Xcode 27 (Swift 6.4) and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`).

### 1. Go to the macOS folder

```bash
cd macos
```

### 2. Copy the build settings

Then set your own bundle identifier in the new file (see below).

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

### 3. Make a local signing certificate

Once per Mac (see below for why).

```bash
./scripts/setup-local-signing.sh
```

### 4. Create the Xcode project

It is made from `project.yml`.

```bash
xcodegen generate
```

### 5. Open it and run

Run the PaneFlip scheme on "My Mac".

```bash
open PaneFlip.xcodeproj
```

**Use your own bundle identifier.** `Config/Local.xcconfig` (ignored by git) holds `PANEFLIP_BUNDLE_ID`; the
example file has a placeholder. macOS ties the permissions the app is given, and its saved settings, to the
bundle identifier, so choose one that belongs to you (reverse-DNS, for example `com.yourname.paneflip`) and keep
using it.
A debug build is a separate app, **PaneFlip Debug**, with the identifier plus `.debug`, so its permissions and
settings never mix with those of a release (`PaneFlip`); grant the permissions to it once.

**Why the signing step:** macOS ties the Accessibility permission to the app's code signature. Ad-hoc signed
debug builds get a new signature on every build, so the permission would be asked for again each time. The script
creates a self-signed certificate in your login keychain (macOS asks for your password once to trust it); every
build is then signed with it and the permission is kept. With an Apple developer account, set `DEVELOPMENT_TEAM`
and your identity in `project.yml` instead.

If you delete and recreate the certificate, quit and reopen Xcode afterwards: a running Xcode remembers the
old certificate and fails with `no identity found` until it is restarted.

### Run the tests

The domain module and its tests build without Xcode. From the `macos` folder:

```bash
swift test
```

The app is an agent app (no Dock icon, no menu bar icon). The first launch asks for the Accessibility permission.

- [`macos/ARCHITECTURE.md`](macos/ARCHITECTURE.md): layers, folders, responsibilities; the file-by-file tree is in [`ARCHITECTURE-LAYOUT.md`](macos/ARCHITECTURE-LAYOUT.md).
- [`CONTRIBUTING.md`](CONTRIBUTING.md): how changes are made.

## Good to know

- **Not for the Mac App Store.** To move other apps' windows PaneFlip needs the Accessibility permission and runs
  without the App Sandbox, and it uses some undocumented system interfaces (private CoreGraphics Services calls
  for desktops and the cursor). A system update can change them.
- **No data leaves your Mac** (the only network use is updating: `Settings ▸ Updates ▸ Check now` asks GitHub for the newest release, and installing downloads it): layouts, memory and settings are local files and preferences.

## Translations

The app's texts are in `macos/Sources/PaneFlip/Resources/Localizable.xcstrings`, and a language is added by
translating that catalog: no code changes. Edit the catalog in a pull request. A language
appears in `Settings ▸ General ▸ Language` as soon as the catalog has it.

## Contributing and security

Issues and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). Report a security problem as
described in [SECURITY.md](SECURITY.md), not in a public issue.

## Platforms

One repository, one folder per platform.

| Platform | Folder | Status |
|---|---|---|
| macOS | [`macos/`](macos/) | Working |
| Windows | `windows/` | Not started |
| Linux | `linux/` | Not started |

Each platform is a self-contained project with its own build, tests and architecture notes, and uses the
platform's native UI and window APIs. Start from the platform's own README or `ARCHITECTURE.md`.

## Adding a platform

Create a new top-level folder (`windows/`, `linux/`, …). Keep platform code inside it; do not share source files
across platforms. Product behaviour that should stay identical (how zones and stacks behave) is the
reference in `macos/ARCHITECTURE.md` and the unit tests of `macos/Sources/PaneFlipCore`.

## License

[MIT](LICENSE).
