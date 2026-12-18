#import <Foundation/Foundation.h>

/// The kept apps as PaneFlip's list holds them: no spacers (the groups' heads are tiles of the running Dock, a list that keeps them gains new ones at
/// every start) and each app once (an app of several zones has a copy of its tile in each).
NSArray *DockOwnKeptEntries(NSArray *tiles);
