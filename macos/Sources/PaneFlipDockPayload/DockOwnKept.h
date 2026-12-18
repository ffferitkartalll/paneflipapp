#import <Foundation/Foundation.h>

/// While PaneFlip runs, the Dock's lists (kept apps, folders, recent apps) are read from and saved to PaneFlip's own preferences: the user's are never written.
BOOL DockOwnKeptRedirect(void);    // once; NO when the Dock's two preference calls could not be turned, and nothing may be saved then
BOOL DockOwnKeptRedirected(void);
/// Closed, what the Dock saves goes nowhere (a save already scheduled too): the tiles of a Dock put back are not PaneFlip's list.
void DockOwnKeptOpen(BOOL open);
/// The bundle ids of PaneFlip's list, in its order.
NSArray<NSString *> *DockOwnKeptApps(void);
/// Tells the list which apps are in a zone now: one that left its zones since the last call leaves the list too (it was there for the zone).
void DockOwnZonedNow(NSSet<NSString *> *zoned);
