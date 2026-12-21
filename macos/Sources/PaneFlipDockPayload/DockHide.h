#import <Foundation/Foundation.h>

/// Slides the bars off the screen with the Dock's own animation (the call the Dock makes to hide itself while the wallpaper changes), once for each bar's
/// visibility object, and not at all when the Dock hides itself already or the calls are not as expected. On the main queue.
void DockSlideAway(NSArray *bars);
/// Takes back every slide-away made (the Dock's own animation shows the bars again); does nothing when none is held. On the main queue.
void DockSlideBack(void);
/// Puts the Dock's bar windows to alpha 0 (the Dock's own level, this process's), so that no stale picture of them stands once the Dock is killed (the window server keeps the
/// last one for a moment); `DockSlideBack` puts them back. On the main queue.
void DockVeilWindows(void);
/// Slides the Dock-level windows of this process that stand on these displays down off the screen (and fades them out) by moving them itself, in a third of a second:
/// a second bar's own hiding is undone by the Dock within a few frames. `DockSlideBack` puts them back. On the main queue.
void DockSlideAwayByHand(NSArray<NSNumber *> *displays);
