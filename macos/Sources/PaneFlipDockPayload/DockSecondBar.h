#import <Foundation/Foundation.h>

/// The Dock bars of the displays the Dock is not on: the Dock's own DockBar class, one more object of it for each such display, with its own window and tiles.
/// Made on the first call and returned by later ones; empty when there is one display or they cannot be made. Main queue, and only for a Dock that is known
/// (`bar` is its DockBar global, `writeGate` the byte whose bits make it skip saving its tile lists; both before the image's slide).
NSArray *DockSecondBars(uintptr_t bar, uintptr_t writeGate);

/// From this call on a second bar never saves its tiles (a display's part of them), and the Dock's own bar saves only into PaneFlip's list (`DockOwnKept`),
/// not at all without it.
/// NO when it cannot be made so.
void DockBarsAim(BOOL force);
BOOL DockBarsStopSaving(uintptr_t bar, uintptr_t writeGate);

/// An icon is being dragged out of this bar.
void DockBarsDragFrom(id bar);
/// Runs `work`, a call into `bar` that is made off any event: the Dock's handlers ask the global for their bar, and it is `bar` meanwhile.
void DockBarsAs(id bar, void (NS_NOESCAPE ^work)(void));

/// The second bars made so far (none before the first call of `DockSecondBars`).
NSArray *DockBarsMade(void);
/// The displays of the second bars made so far, as numbers.
NSArray<NSNumber *> *DockBarsDisplays(void);
