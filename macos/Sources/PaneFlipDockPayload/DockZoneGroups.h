#import <Foundation/Foundation.h>

/// Groups the Dock's app tiles by zone (see DockZoneGroups.m). Safe on any Dock: one that is not known is left alone.
/// Registers for the app's word (the groups file changed, an app came or went) and arranges once the Dock has its tiles; call once, on the main queue.
void DockZoneGroupsStart(void);
/// Puts the order the Dock had back and takes the added tiles away (the app has ended); on the main queue.
void DockZoneGroupsRevert(void);
