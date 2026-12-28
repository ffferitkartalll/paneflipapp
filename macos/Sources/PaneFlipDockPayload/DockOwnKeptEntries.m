#import "DockOwnKeptEntries.h"

NSArray *DockOwnKeptWithoutSpacers(NSArray *tiles) {
    return [tiles filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *tile, NSDictionary *bindings) {
        return [tile isKindOfClass:[NSDictionary class]] && ![tile[@"tile-type"] hasSuffix:@"spacer-tile"];
    }]];
}

NSArray *DockOwnKeptEntries(NSArray *tiles) {
    NSMutableArray *kept = [NSMutableArray array];
    NSMutableSet *apps = [NSMutableSet set];
    for (NSDictionary *tile in DockOwnKeptWithoutSpacers(tiles)) {
        id bundle = tile[@"tile-data"][@"bundle-identifier"];
        if (bundle && [apps containsObject:bundle]) continue;
        if (bundle) [apps addObject:bundle];
        [kept addObject:tile];
    }
    return kept;
}

NSArray *DockOwnKeptRecents(NSArray *tiles, NSArray<NSString *> *kept) {
    return [tiles filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *tile, NSDictionary *bindings) {
        return [tile isKindOfClass:[NSDictionary class]] && ![kept containsObject:tile[@"tile-data"][@"bundle-identifier"]];
    }]];
}
