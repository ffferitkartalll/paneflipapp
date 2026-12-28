#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

/// The cards of the open Mission Control as the app moves and points at them (macOS 26); on the main queue but for `DockExposeCardDrawn` and `DockExposeLabelAlpha`, asked from any thread.

/// Listens to the app; `frameHidden` takes the system's frame round a card out of sight and back. NO when the app could not reach this Dock.
BOOL DockExposeCardsStart(void (^frameHidden)(BOOL hidden));
/// The Dock is about to draw a window at `bounds`: gives where to draw it, moved along while the app has taken it.
CGRect DockExposeCardDrawn(CFTypeRef transaction, uint32_t window, CGRect bounds);
/// The window with the icon and the name of a zone's app was made. The window server cuts the cards at the edges of their display, but not these: one beyond the
/// edge (its zone is on a screen beyond it) would stand on the display next to it, so it is out of sight there.
void DockExposeLabelMade(uint32_t window, uint32_t zone);
/// The display a zone is laid out for.
void DockExposeZoneDisplay(uint32_t zone, CGRect display);
/// The Dock is about to give a window this alpha: gives the one to use.
float DockExposeLabelAlpha(uint32_t window, float alpha);
/// Mission Control has gone: nothing is taken, no place is kept.
void DockExposeCardsForget(void);
