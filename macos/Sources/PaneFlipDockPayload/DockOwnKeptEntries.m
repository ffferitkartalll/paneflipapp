#import "DockOwnKeptEntries.h"

NSArray *DockOwnKeptEntries(NSArray *tiles) {
    NSMutableArray *kept = [NSMutableArray array];
    NSMutableSet *apps = [NSMutableSet set];
    for (NSDictionary *tile in tiles) {
        if (![tile isKindOfClass:[NSDictionary class]] || [tile[@"tile-type"] hasSuffix:@"spacer-tile"]) continue;
        id bundle = tile[@"tile-data"][@"bundle-identifier"];
        if (bundle && [apps containsObject:bundle]) continue;
        if (bundle) [apps addObject:bundle];
        [kept addObject:tile];
    }
    return kept;
}
