#import "DockExposeCards.h"
#import "DockWindowServer.h"
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <os/lock.h>

// The app's commands, in the order it sends them (`DockZoneCards` in the app has the same numbers): the windows to take, how far the taken ones are drawn
// from where they were taken, all let go, the pointer's place and a click there without the pointer.
enum { cardsTake = 1, cardsMove, cardsDrop, cardsHover, cardsClick };

/// Where the Dock last had each window drawn, and where each taken one was then. The Dock draws on threads of its own too: these and the labels only under the lock.
static os_unfair_lock cardsLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSNumber *, NSValue *> *places, *taken;
static double movedBy;
static void (^hideFrame)(BOOL);

enum { labelLimit = 128, zoneLimit = 64 };   // shortcut: labels past this many also show on the display next to theirs; raise it if seen
/// The icons with their names: whose zone each is, the alpha the Dock asked for last and whether it is beyond the edge of its display.
static struct Label { uint32_t window, zone; float alpha; BOOL away; } labels[labelLimit];
static int labelCount;
static CGRect displays[zoneLimit];

static struct Label *labelOf(uint32_t window) {
    for (int i = 0; i < labelCount; i++) if (labels[i].window == window) return &labels[i];
    return NULL;
}

void DockExposeLabelMade(uint32_t window, uint32_t zone) {
    os_unfair_lock_lock(&cardsLock);
    if (labelCount < labelLimit && zone < zoneLimit) labels[labelCount++] = (struct Label){window, zone, 1, NO};
    os_unfair_lock_unlock(&cardsLock);
}

void DockExposeZoneDisplay(uint32_t zone, CGRect display) {
    os_unfair_lock_lock(&cardsLock);
    if (zone < zoneLimit) displays[zone] = display;
    os_unfair_lock_unlock(&cardsLock);
}

float DockExposeLabelAlpha(uint32_t window, float alpha) {
    os_unfair_lock_lock(&cardsLock);
    struct Label *label = labelOf(window);
    if (label) label->alpha = alpha;
    if (label && label->away) alpha = 0;
    os_unfair_lock_unlock(&cardsLock);
    return alpha;
}

/// A window is drawn at `place`: a label goes out of sight beyond the edge of its display, and comes back with it. Under the lock.
static void look(CFTypeRef transaction, uint32_t window, CGRect place) {
    struct Label *label = labelOf(window);
    if (!label) return;
    BOOL away = !CGRectContainsPoint(displays[label->zone], CGPointMake(CGRectGetMidX(place), CGRectGetMidY(place)));
    if (away == label->away) return;
    label->away = away;
    WindowServer()->setSystemAlpha(transaction, window, away ? 0 : label->alpha);
}

CGRect DockExposeCardDrawn(CFTypeRef transaction, uint32_t window, CGRect bounds) {
    NSNumber *number = @(window);
    os_unfair_lock_lock(&cardsLock);
    places[number] = @(bounds);
    NSValue *from = taken[number];
    if (from) bounds = CGRectOffset(from.rectValue, movedBy, 0);
    look(transaction, window, bounds);
    os_unfair_lock_unlock(&cardsLock);
    return bounds;
}

void DockExposeCardsForget(void) {
    os_unfair_lock_lock(&cardsLock);
    [places removeAllObjects];
    labelCount = 0;
    BOOL any = taken.count > 0;
    [taken removeAllObjects];
    os_unfair_lock_unlock(&cardsLock);
    if (any) hideFrame(NO);
}

/// Draws the taken windows where they are now: moved along, or, let go, where the Dock has them.
static void draw(BOOL letGo) {
    CFTypeRef transaction = WindowServer()->begin(WindowServer()->connection());
    os_unfair_lock_lock(&cardsLock);
    for (NSNumber *window in taken) {
        CGRect place = letGo ? places[window].rectValue : CGRectOffset(taken[window].rectValue, movedBy, 0);
        WindowServer()->setLockedBounds(transaction, window.unsignedIntValue, place);
        look(transaction, window.unsignedIntValue, place);
    }
    if (letGo) [taken removeAllObjects];
    os_unfair_lock_unlock(&cardsLock);
    WindowServer()->commit(transaction, 0);
    CFRelease(transaction);
}

/// Hands the Dock a mouse event at the point where its own come in, as if the mouse were there.
static void mouse(CGEventType type, CGPoint point) {
    id events = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"ECModalEventController"), sel_getUid("sharedController"));
    CGEventRef event = CGEventCreateMouseEvent(NULL, type, point, kCGMouseButtonLeft);
    if (!event) return;
    if (type != kCGEventMouseMoved) CGEventSetIntegerValueField(event, kCGMouseEventClickState, 1);
    __unsafe_unretained id window = nil, layer = nil;   // the open Mission Control has its own
    ((void (*)(id, SEL, CGEventRef, __unsafe_unretained id *, __unsafe_unretained id *, uint64_t))objc_msgSend)(events, sel_getUid("handleEvent:windows:topLayers:windowCount:"), event, &window, &layer, 1);
    CFRelease(event);
}

static CFDataRef hear(CFMessagePortRef port, SInt32 command, CFDataRef data, void *context) {
    const void *bytes = data ? CFDataGetBytePtr(data) : NULL;
    size_t length = data ? (size_t)CFDataGetLength(data) : 0;
    double values[2] = {0, 0};
    memcpy(values, bytes, MIN(length, sizeof(values)));
    switch (command) {
        case cardsTake:
            os_unfair_lock_lock(&cardsLock);
            movedBy = 0;
            for (size_t i = 0; i < length / sizeof(uint32_t); i++) {
                NSNumber *window = @(((const uint32_t *)bytes)[i]);
                if (places[window]) taken[window] = places[window];
            }
            os_unfair_lock_unlock(&cardsLock);
            hideFrame(YES);
            break;
        case cardsMove:
            os_unfair_lock_lock(&cardsLock);
            movedBy = values[0];
            os_unfair_lock_unlock(&cardsLock);
            draw(NO);
            break;
        case cardsDrop:
            draw(YES);
            hideFrame(NO);
            break;
        case cardsHover:
            mouse(kCGEventMouseMoved, CGPointMake(values[0], values[1]));
            break;
        case cardsClick:
            mouse(kCGEventLeftMouseDown, CGPointMake(values[0], values[1]));
            mouse(kCGEventLeftMouseUp, CGPointMake(values[0], values[1]));
            break;
    }
    return NULL;
}

BOOL DockExposeCardsStart(void (^frameHidden)(BOOL hidden)) {
    hideFrame = [frameHidden copy];
    places = [NSMutableDictionary dictionary];
    taken = [NSMutableDictionary dictionary];
    CFMessagePortRef port = CFMessagePortCreateLocal(NULL, CFSTR("dev.paneflip.dockCards"), hear, NULL, NULL);
    if (!port) return NO;
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMessagePortCreateRunLoopSource(NULL, port, 0), kCFRunLoopCommonModes);
    return YES;
}
