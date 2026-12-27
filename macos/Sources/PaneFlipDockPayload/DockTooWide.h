#import <CoreGraphics/CoreGraphics.h>

/// Whether the Dock would have to make its icons smaller than the user's size (`desiredTileSize`) for a bar of so many tiles to fit a display as wide as `display`: its own sum. An icon has an inset at
/// each side that grows with the size, the bar two tiles more than it holds, and it may be 12 points wider than the display. A display that is gone has no width: nothing is too wide for it.
static inline BOOL DockTooWide(CGFloat tiles, CGFloat tileSize, CGFloat display) {
    CGFloat inset = tileSize > 127 ? 3 : tileSize > 47 ? 2 : 1;
    return display > 0 && (tiles + 2) * (tileSize + 2 * inset) > display + 12;
}

/// The width the Dock is to compare with the display's as it lays a bar out: `asked` is the bar and two tiles more, each `tile` wide with its insets. It makes the icons smaller, and so the Dock lower, when
/// that is more than the display. It is told the display's own width as long as the bar itself is no wider than that without its `spare` tiles, the icons that are not running: they go (`DockTooWide`) without
/// the Dock's height changing, also when several tiles come in at once (the ends of the bar are out of sight for that moment).
static inline CGFloat DockWidthToFit(CGFloat asked, CGFloat tile, CGFloat display, CGFloat spare) {
    return display > 0 && asked > display && asked - (2 + spare) * tile <= display ? display : asked;
}
