#import <Foundation/Foundation.h>

/// A parked tile: one taken out of the bar, hidden with its layers still in the bar's window. Only that very tile comes back for a zone;
/// another tile of the app (a copy, or one made for it) leaves it hidden, and a tile of the app standing in the bar again lets the parked one go.
/// The parked tile to show for `wanted`, taken out of `parked`; nil when the tile is not the parked one.
static inline id DockParkedTileTaken(NSMutableDictionary<NSString *, id> *parked, NSString *bundle, id wanted) {
    id tile = parked[bundle];
    if (!tile || tile != wanted) return nil;
    [parked removeObjectForKey:bundle];
    return tile;
}

/// Lets go of a parked tile whose app has a tile of its own standing in the bar (`standing` is nil when none is).
static inline void DockParkedTileStanding(NSMutableDictionary<NSString *, id> *parked, NSString *bundle, id standing) {
    if (bundle && standing) [parked removeObjectForKey:bundle];
}
