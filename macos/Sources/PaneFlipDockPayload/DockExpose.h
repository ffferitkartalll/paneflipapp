#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

/// Mission Control on macOS 26, which the Dock draws itself (on 27 WindowManager does, and its loader changes it there): the zones held are laid out by
/// the Dock's own code, each in its own place, and every window outside them stays as it is.

/// What is held: the zones' frames (top-left origin), the zone of each window shown, where windows moved in the open Mission Control stand now (the Dock does not
/// look again), the displays left alone and the colour of the frame round a card.
@interface DockExposeZones : NSObject
@property (nonatomic, copy) NSArray<NSValue *> *frames;
@property (nonatomic, copy) NSDictionary<NSNumber *, NSNumber *> *zoneOfWindow;
@property (nonatomic, copy) NSDictionary<NSNumber *, NSDictionary *> *moved;
@property (nonatomic, copy) NSSet<NSNumber *> *displaysLeftOut;
@property (nonatomic, strong) id color;   // a CGColor, or nil for the system's
@end

/// Whether this Dock draws Mission Control itself.
BOOL DockExposeDraws(void);
/// Takes the Dock's Mission Control over, once; on the main queue. NO when something was not where it is known to be: then it stays the system's.
BOOL DockExposeStart(void);
/// Holds these zones from now on, or none (nil): the Mission Control opened next shows them, and one open already lays them out at once. From any queue.
void DockExposeHold(DockExposeZones *zones);
DockExposeZones *DockExposeHeld(void);
/// Asked on the main queue when a gesture is about to open Mission Control; NO keeps it closed.
extern BOOL (^DockExposeGestureMayStart)(void);
/// Whether a Mission Control (or App Exposé) of the Dock is on screen.
BOOL DockExposeShows(void);
