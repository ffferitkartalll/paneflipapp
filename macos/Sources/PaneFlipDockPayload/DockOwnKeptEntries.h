#import <Foundation/Foundation.h>

/// The kept apps as PaneFlip's list holds them: no spacers (the groups' heads are tiles of the running Dock, a list that keeps them gains new ones at
/// every start) and each app once (an app of several zones has a copy of its tile in each).
NSArray *DockOwnKeptEntries(NSArray *tiles);
/// The kept folders and files: no spacers either (the end button's tile stands after the Dock's separator, so the Dock saves it among them); nothing else is left out.
NSArray *DockOwnKeptWithoutSpacers(NSArray *tiles);
/// The recent apps, each once and without the kept ones: at its start the Dock makes a tile for every entry of both lists. An app opened before it got a
/// zone is in both, and one opened and quit twice stands twice among the recent ones.
NSArray *DockOwnKeptRecents(NSArray *tiles, NSArray<NSString *> *kept);
