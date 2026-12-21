#import <Foundation/Foundation.h>

/// Groups the Dock's app tiles by zone (see DockZoneGroups.m). Safe on any Dock: one that is not known is left alone.
/// Registers for the app's word (the groups file changed, an app came or went) and arranges once the Dock has its tiles; call once, on the main queue.
void DockZoneGroupsStart(void);
/// Puts the order the Dock had back and takes the added tiles away (the app has ended); on the main queue.
void DockZoneGroupsRevert(void);
/// Slides the Dock's bars off the screen with the Dock's own animation, and back; on the main queue, for a Dock that is known only.
void DockZoneGroupsSlideAway(void);
void DockZoneGroupsSlideBack(void);
/// The app has ended: the Dock slides off the screen and its windows go clear, for the watcher to restart it; `DockZoneGroupsSlideBack` or `Revert` undoes it.
void DockZoneGroupsGoodbye(void);
