#import <Foundation/Foundation.h>

/// The groups file's entries (@[zone, isCopy, bundle, display, label, hidden]) as they stand in the bar of `display`: a zone's apps that run, or the "-" of an empty zone, as the file has them. A zone with
/// some that do not run goes on with the entry of its button, one with no bundle but a seventh member, the list of theirs, and with those apps after it unless the zone `hides` them (each entry says so).
static inline NSArray<NSArray *> *DockShownEntries(NSArray<NSArray *> *groups, NSString *display, BOOL (NS_NOESCAPE ^runs)(NSString *bundle), BOOL (NS_NOESCAPE ^hides)(NSArray *entry)) {
    NSMutableArray<NSArray *> *shown = [NSMutableArray array];
    NSMutableSet<NSString *> *stands = [NSMutableSet set];
    NSUInteger button = NSNotFound;
    for (NSArray *entry in groups) {
        if (![entry[3] isEqualToString:display]) continue;
        NSString *bundle = entry[2];
        NSNumber *hidden = @(hides(entry));
        if (button != NSNotFound && ![shown[button][0] isEqual:entry[0]]) button = NSNotFound;
        BOOL open = [bundle isEqualToString:@"-"] || runs(bundle);
        if (!open) {
            if (button == NSNotFound) {
                button = shown.count;
                [shown addObject:@[entry[0], @NO, @"", entry[3], entry[4], hidden, [NSMutableArray array]]];
            }
            [shown[button][6] addObject:bundle];
            if (hidden.boolValue) continue;
        }
        // Hidden in its first zone, an app has its own tile in the next one.
        BOOL copy = [entry[1] boolValue] && [stands containsObject:bundle];
        [stands addObject:bundle];
        [shown insertObject:@[entry[0], @(copy), bundle, entry[3], entry[4], hidden] atIndex:open && button != NSNotFound ? button++ : shown.count];
    }
    return shown;
}

/// The zones that do not hide them in these entries.
static inline NSMutableSet<NSNumber *> *DockOpenZones(NSArray<NSArray *> *entries) {
    NSMutableSet<NSNumber *> *open = [NSMutableSet set];
    for (NSArray *entry in entries) if (![entry[5] boolValue]) [open addObject:entry[0]];
    return open;
}
/// The entries with the zones in `open` showing them and the others hiding them.
static inline NSArray<NSArray *> *DockEntriesWithOpen(NSArray<NSArray *> *groups, NSString *display, NSSet<NSNumber *> *open, BOOL (NS_NOESCAPE ^runs)(NSString *bundle)) {
    return DockShownEntries(groups, display, runs, ^BOOL(NSArray *entry) { return ![open containsObject:entry[0]]; });
}
/// The entries while the icons that go from `before` to `after` shrink: the ones that come are not there yet, they grow once those are gone.
static inline NSArray<NSArray *> *DockEntriesBetween(NSArray<NSArray *> *before, NSArray<NSArray *> *after, NSArray<NSArray *> *groups, NSString *display, BOOL (NS_NOESCAPE ^runs)(NSString *bundle)) {
    NSMutableSet<NSNumber *> *open = DockOpenZones(before);
    [open intersectSet:DockOpenZones(after)];
    return DockEntriesWithOpen(groups, display, open, runs);
}

/// A click on a zone's button. Returns whether it is the zone's lasting choice, which the app keeps and writes into the file; while the bar is too wide it is not, and the bar is to be arranged for it.
static inline BOOL DockZoneClicked(NSNumber *zone, NSMutableSet<NSNumber *> *opened, NSNumber *__strong *clicked, BOOL tight) {
    BOOL open = [opened containsObject:zone];
    // The second of two quick clicks takes the first back.
    *clicked = open || [zone isEqual:*clicked] ? nil : zone;
    if (tight && open) [opened removeObject:zone];
    return !tight;
}
/// The entries as the bar has room for them (`tooWide` says when it has none): with the zones as the user set them, or, too wide (`tight`), with the apps that do not run hidden in every zone but those in `opened`, the ones that
/// stand open. The zone whose button was `clicked` to show them comes in beside these or, with no room for all, in their place; with none for it alone nothing changes. Whatever else makes the bar too wide hides them in every zone.
static inline NSArray<NSArray *> *DockFittingEntries(NSArray<NSArray *> *groups, NSString *display, NSMutableSet<NSNumber *> *opened, NSNumber *__strong *clicked, BOOL *tight, BOOL (NS_NOESCAPE ^runs)(NSString *bundle),
                                                     BOOL (NS_NOESCAPE ^tooWide)(NSArray<NSArray *> *entries)) {
    NSArray<NSArray *> *shown = DockShownEntries(groups, display, runs, ^BOOL(NSArray *entry) { return [entry[5] boolValue]; });
    NSNumber *zone = *clicked;
    BOOL was = *tight;
    *tight = tooWide(shown);
    if (!*tight) {
        [opened setSet:DockOpenZones(shown)];
        // An arrangement that comes before the app has written the click into the file leaves it to the next.
        if (zone && [opened containsObject:zone]) *clicked = nil;
        return shown;
    }
    *clicked = nil;
    for (NSSet<NSNumber *> *open in zone ? @[[opened setByAddingObject:zone], [NSSet setWithObject:zone], [opened copy]] : was ? @[[opened copy]] : @[]) {
        shown = DockEntriesWithOpen(groups, display, open, runs);
        if (tooWide(shown)) continue;
        [opened setSet:open];
        return shown;
    }
    [opened removeAllObjects];
    return DockEntriesWithOpen(groups, display, opened, runs);
}
