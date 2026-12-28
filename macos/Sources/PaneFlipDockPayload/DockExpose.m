#import "DockExpose.h"
#import "DockExposeCards.h"
#import "DockRebind.h"
#import "DockWindowServer.h"
#import <QuartzCore/QuartzCore.h>
#import <notify.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <os/log.h>
#import <pthread.h>

BOOL (^DockExposeGestureMayStart)(void);

@implementation DockExposeZones
@end

static os_unfair_lock heldLock = OS_UNFAIR_LOCK_INIT;
static DockExposeZones *held;

DockExposeZones *DockExposeHeld(void) {
    os_unfair_lock_lock(&heldLock);
    DockExposeZones *zones = held;
    os_unfair_lock_unlock(&heldLock);
    return zones;
}

static os_log_t exposeLog(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("dev.paneflip.dockPayload", "expose"); });
    return log;
}

// MARK: the Dock's Swift values

extern void *swift_allocObject(void *type, size_t size, size_t alignmentMask);
extern void *swift_bridgeObjectRetain(void *);
extern void swift_bridgeObjectRelease(void *);
extern void *objc_retain(void *);
extern void *swift_weakInit(void *weak, void *object);
extern void *swift_weakLoadStrong(void *weak);
extern void swift_weakDestroy(void *weak);
extern void swift_release(void *);

/// A native Swift array; its elements follow it. The empty one is a constant of the Swift runtime.
typedef struct { uint64_t type, references, count, capacity; } SwiftArray;
extern SwiftArray _swiftEmptyArrayStorage;

static BOOL isNative(void *array) { return (uintptr_t)array >> 62 == 0; }
static SwiftArray *arrayAt(void *array) { return (SwiftArray *)((uintptr_t)array & 0x0ffffffffffffff8); }
static char *elements(SwiftArray *array) { return (char *)(array + 1); }
static SwiftArray *newArray(SwiftArray *like, size_t count, size_t size) {
    SwiftArray *array = swift_allocObject((__bridge void *)object_getClass((__bridge id)(void *)like), sizeof(SwiftArray) + count * size, 7);
    array->count = count;
    array->capacity = count * 2;
    return array;
}

/// One array out of several, taking them over. An element is `size` bytes, with objects at `objects` (-1 ends) and an array at `inner` (-1 for none).
static void *joined(void **arrays, int count, size_t size, const int *objects, int inner) {
    size_t total = 0;
    SwiftArray *first = NULL;
    for (int i = 0; i < count; i++) {
        SwiftArray *array = arrayAt(arrays[i]);
        total += array->count;
        if (array->count && !first) first = array;
    }
    if (!first) return arrays[0];
    SwiftArray *all = newArray(first, total, size);
    char *to = elements(all);
    for (int i = 0; i < count; i++) {
        SwiftArray *array = arrayAt(arrays[i]);
        memcpy(to, elements(array), array->count * size);
        for (size_t k = 0; k < array->count; k++, to += size) {
            for (const int *at = objects; *at >= 0; at++) objc_retain(*(void **)(to + *at));
            if (inner >= 0) swift_bridgeObjectRetain(*(void **)(to + inner));
        }
        swift_bridgeObjectRelease(arrays[i]);
    }
    return all;
}

// MARK: the Dock's Mission Control

/// Where the fields stand, found by their names.
static struct { ptrdiff_t windows, stage, highlight, title, clusters, icons, connection; } field;
#define FIELD(object, name) (*(void **)((char *)(object) + field.name))

static ptrdiff_t offsetOf(const char *className, const char *name) {
    Ivar ivar = class_getInstanceVariable(objc_getClass(className), name);
    return ivar ? ivar_getOffset(ivar) : 0;
}

static const char *const controllerClass = "_TtC8DockCore19UserSpaceController", *const groupedClass = "_TtC8DockCore26GroupedUserSpaceController";
/// Every zone's run of the layout by apps marks its windows with the zone in the top byte of their connection, so an app with windows in two zones gets an icon and a name in each.
static const uint32_t connectionBits = 0xffffff;
enum { zoneShift = 24, zoneLimit = 64, controllerLimit = 32 };

/// The layouts of the open Mission Control (one for each desktop it shows), held weakly.
static void *controllers[controllerLimit];
static int controllerCount;

typedef void (*Layout)(void);
static Layout plainLayout, groupedLayout;

/// Calls the system's layout: the area in d0 to d3, whether the windows' real frames are asked for in w0, the controller in x20 as Swift has it.
extern void *callLayout(CGRect area, uint64_t real, void *controller, Layout layout);
extern void enterPlain(void), enterGrouped(void);
__asm__(".text\n.p2align 2\n"
        "_enterPlain: mov x1, x20\n mov x2, #0\n b _layZones\n"
        "_enterGrouped: mov x1, x20\n mov x2, #1\n b _layZones\n"
        "_callLayout: pacibsp\n stp x29, x30, [sp, #-32]!\n mov x29, sp\n str x20, [sp, #16]\n mov x20, x1\n blraaz x2\n"
        " ldr x20, [sp, #16]\n ldp x29, x30, [sp], #32\n retab\n");

static uint32_t numberOf(void *window) { return ((uint32_t (*)(id, SEL))objc_msgSend)((__bridge id)window, sel_getUid("wid")); }

/// An array of its own with the windows of one zone, or of all of them (-1).
static void *windowsOf(DockExposeZones *zones, void *list, int zone) {
    SwiftArray *all = arrayAt(list);
    void **windows = (void **)elements(all);
    size_t count = 0;
    void **kept = malloc((all->count + 1) * sizeof(void *));
    for (size_t i = 0; i < all->count; i++) {
        NSNumber *of = zones.zoneOfWindow[@(numberOf(windows[i]))];
        if (of && (zone < 0 || of.intValue == zone)) kept[count++] = windows[i];
    }
    SwiftArray *array = count ? newArray(all, count, sizeof(void *)) : &_swiftEmptyArrayStorage;
    for (size_t i = 0; i < count; i++) ((void **)elements(array))[i] = objc_retain(kept[i]);
    free(kept);
    return array;
}

static void mark(void *list, uint32_t zone) {
    SwiftArray *array = arrayAt(list);
    for (size_t i = 0; i < array->count; i++) {
        uint32_t *connection = (uint32_t *)(((char **)elements(array))[i] + field.connection);
        *connection = (*connection & connectionBits) | zone << zoneShift;
    }
}

static void remember(void *controller) {
    for (int i = 0; i < controllerCount; i++) {
        void *known = swift_weakLoadStrong(&controllers[i]);
        if (known) swift_release(known);
        if (known == controller) return;
    }
    if (controllerCount < controllerLimit) swift_weakInit(&controllers[controllerCount++], controller);
}

static void forgetControllers(void) {
    while (controllerCount) swift_weakDestroy(&controllers[--controllerCount]);
}

/// The frame round the card under the pointer: the app's colour, and out of sight while the app moves the cards.
static void dressHighlight(void *controller, DockExposeZones *zones) {
    CALayer *highlight = (__bridge CALayer *)FIELD(controller, highlight);
    if (zones.color) highlight.borderColor = (__bridge CGColorRef)zones.color;
}

/// The Dock writes "No Available Windows" over a desktop without windows; a zone without any says nothing.
static void hideTitle(void *controller, BOOL hidden) {
    id title = (__bridge id)FIELD(controller, title);
    Ivar ivar = title ? class_getInstanceVariable(object_getClass(title), "layer") : NULL;
    if (ivar) ((__bridge CALayer *)*(void **)((char *)(__bridge void *)title + ivar_getOffset(ivar))).hidden = hidden;
}

/// The zone laid out now, while the system's layout runs for it: it asks every window where it stands, and one that stands elsewhere (beyond the edge, or
/// where it was before a scroll) is told to be in its zone, or its cards come out smaller. Only on the main thread.
static const CGRect *layingOut;

/// The window moved inside the zone, centred on it when larger.
static CGRect inside(CGRect window, CGRect zone) {
    window.origin.x = window.size.width > zone.size.width ? CGRectGetMidX(zone) - window.size.width / 2 : MIN(MAX(window.origin.x, zone.origin.x), CGRectGetMaxX(zone) - window.size.width);
    window.origin.y = window.size.height > zone.size.height ? CGRectGetMidY(zone) - window.size.height / 2 : MIN(MAX(window.origin.y, zone.origin.y), CGRectGetMaxY(zone) - window.size.height);
    return window;
}

static BOOL standInZone(const char *getter) {
    SEL selector = sel_getUid(getter);
    Method method = class_getInstanceMethod(objc_getClass("WAWindow"), selector);
    if (!method) return NO;
    CGRect (*frame)(id, SEL) = (void *)method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^CGRect(id self) {
        if (!layingOut || !pthread_main_np()) return frame(self, selector);
        CGRect own;
        NSDictionary *moved = DockExposeHeld().moved[@(numberOf((__bridge void *)self))];
        if (!moved || !CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)moved, &own)) own = frame(self, selector);
        return inside(own, *layingOut);
    }));
    return YES;
}

/// The whole display a stage (or its largest part) is on.
static CGRect displayOf(CGRect stage) {
    CGDirectDisplayID display = 0;
    uint32_t count = 0;
    CGGetDisplaysWithPoint(CGPointMake(CGRectGetMidX(stage), CGRectGetMidY(stage)), 1, &display, &count);
    return count ? CGDisplayBounds(display) : stage;
}

/// Tells of each window the Dock makes for the icon and the name of an app, with the zone in its marked connection.
static BOOL hearOfLabels(void) {
    Class window = objc_getClass("WAWindow"), label = objc_getClass("_TtC8DockCore13AppIconWindow");
    SEL selector = sel_getUid("initWithLocal:frame:connection:");
    Method method = class_getInstanceMethod(window, selector);
    ptrdiff_t connection = offsetOf("_TtC8DockCore13AppIconWindow", "appConnection");
    if (!method || !connection) return NO;
    id (*make)(id, SEL, uint32_t, CGRect, uint32_t) = (void *)method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^id(__unsafe_unretained id self, uint32_t number, CGRect frame, uint32_t owner) {
        id made = make(self, selector, number, frame, owner);
        if (made && object_getClass(made) == label && DockExposeHeld()) DockExposeLabelMade(number, *(uint32_t *)((char *)(__bridge void *)made + connection) >> zoneShift);
        return made;
    }));
    return YES;
}

/// The system's own layout, run once for each zone with the zone for its area, so a zone looks as a whole display does (by apps too). The windows of no zone are not the controller's from then on.
__attribute__((used)) void *layZones(CGRect area, uint64_t real, void *controller, uint64_t grouped) {
    Layout layout = grouped ? groupedLayout : plainLayout;
    DockExposeZones *zones = DockExposeHeld();
    void *all = FIELD(controller, windows);
    if (!zones || !isNative(all)) return callLayout(area, real, controller, layout);
    remember(controller);
    dressHighlight(controller, zones);
    void *shown = windowsOf(zones, all, -1);
    void *results[zoneLimit], *clusters[zoneLimit];
    CGRect stage = *(CGRect *)((char *)controller + field.stage), display = displayOf(stage);
    int count = 0;
    for (NSUInteger zone = 0; zone < MIN(zones.frames.count, (NSUInteger)zoneLimit); zone++) {
        void *own = windowsOf(zones, shown, (int)zone);
        if (!arrayAt(own)->count) continue;
        FIELD(controller, windows) = own;
        if (grouped) mark(own, (uint32_t)zone);
        DockExposeZoneDisplay((uint32_t)zone, display);
        CGRect frame = zones.frames[zone].rectValue;
        layingOut = &frame;
        results[count] = callLayout(frame, real, controller, layout);
        layingOut = NULL;
        if (grouped) {
            mark(own, 0);
            clusters[count] = swift_bridgeObjectRetain(FIELD(controller, clusters));
        }
        count++;
        swift_bridgeObjectRelease(own);
    }
    FIELD(controller, windows) = shown;
    swift_bridgeObjectRelease(all);
    hideTitle(controller, !count);
    if (!count) return callLayout(area, real, controller, layout);
    if (grouped) {
        void *before = FIELD(controller, clusters);
        FIELD(controller, clusters) = joined(clusters, count, 0x20, (const int[]){0x10, 0x18, -1}, 8);   // connection, windows, icon, associated window
        swift_bridgeObjectRelease(before);
    }
    return joined(results, count, 0x28, (const int[]){0, -1}, -1);   // window, frame
}

/// The Dock never takes an app's icon away while Mission Control is open: one whose last window left its zone is out of sight until the zone has one again.
static void showIconsOfGroups(void *controller) {
    typedef struct { uint64_t type, references, count; uint8_t unused[8], scale; void *unused2; uint32_t *keys; void **values; uint64_t used[]; } SwiftDictionary;
    SwiftDictionary *icons = FIELD(controller, icons);
    if (!isNative(icons) || !icons->count) return;
    SwiftArray *clusters = arrayAt(FIELD(controller, clusters));
    CFTypeRef transaction = WindowServer()->begin(WindowServer()->connection());
    for (size_t i = 0; i < (size_t)1 << icons->scale; i++) {
        if (!(icons->used[i / 64] >> i % 64 & 1)) continue;
        BOOL grouped = NO;
        for (size_t k = 0; k < clusters->count && !grouped; k++) grouped = *(uint32_t *)(elements(clusters) + k * 0x20) == icons->keys[i];
        ((void (*)(id, SEL, float, CFTypeRef))objc_msgSend)((__bridge id)icons->values[i], sel_getUid("setSystemAlphaImmediate:with:"), grouped, transaction);
    }
    WindowServer()->commit(transaction, 0);
    CFRelease(transaction);
}

/// The zones changed while Mission Control is open: the cards go to their new places at once.
static void layOutAgain(void) {
    for (int i = 0; i < controllerCount; i++) {
        void *controller = swift_weakLoadStrong(&controllers[i]);
        if (!controller) continue;
        BOOL grouped = object_getClass((__bridge id)controller) == objc_getClass(groupedClass);
        void *result = layZones(*(CGRect *)((char *)controller + field.stage), 1, controller, grouped);   // 1: from the windows' own frames, not the cards'
        SwiftArray *cards = arrayAt(result);
        for (size_t k = 0; k < cards->count; k++) {
            char *card = elements(cards) + k * 0x28;
            CGRect frame;
            memcpy(&frame, card + 8, sizeof(frame));
            ((void (*)(id, SEL, CGRect))objc_msgSend)((__bridge id)*(void **)card, sel_getUid("setSystemFrame:"), frame);
        }
        swift_bridgeObjectRelease(result);
        if (grouped) showIconsOfGroups(controller);
        swift_release(controller);
    }
}

void DockExposeHold(DockExposeZones *zones) {
    os_unfair_lock_lock(&heldLock);
    DockExposeZones *before = held;
    if (before.moved && zones) {   // told once each
        NSMutableDictionary *moved = [before.moved mutableCopy];
        [moved addEntriesFromDictionary:zones.moved ?: @{}];
        zones.moved = moved;
    }
    held = zones;
    os_unfair_lock_unlock(&heldLock);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (DockExposeHeld() != zones) return;   // a newer one is on its way
        if (zones) { if (before) layOutAgain(); return; }
        forgetControllers();
        DockExposeCardsForget();
    });
}

// MARK: what the Dock asks of the window server

/// The level of the Dock's row of desktops, a window over the whole display.
static const int desktopsRowLevel = 18;

static CGError (*setMenuBarAlpha)(void *, float, uint64_t);
static CGError menuBarAlpha(void *transaction, float alpha, uint64_t space) {
    return setMenuBarAlpha(transaction, DockExposeHeld() ? 1 : alpha, space);
}

/// Another app's window (the desktop's icons, a widget) on a display left alone.
static BOOL isLeftAlone(DockExposeZones *zones, uint32_t window) {
    int connection = WindowServer()->connection(), owner = 0;
    CGRect bounds;
    CGDirectDisplayID display = 0;
    uint32_t count = 0;
    return zones.displaysLeftOut.count && WindowServer()->owner(connection, window, &owner) == kCGErrorSuccess && owner != connection
        && WindowServer()->bounds(connection, window, &bounds) == kCGErrorSuccess && CGGetDisplaysWithRect(bounds, 1, &display, &count) == kCGErrorSuccess
        && count && [zones.displaysLeftOut containsObject:@(display)];
}

static CGError (*setSystemAlpha)(void *, uint32_t, float);
static CGError systemAlpha(void *transaction, uint32_t window, float alpha) {
    DockExposeZones *zones = alpha < 1 ? DockExposeHeld() : nil;
    return setSystemAlpha(transaction, window, zones && isLeftAlone(zones, window) ? 1 : DockExposeLabelAlpha(window, alpha));
}

static CGError (*setLevel)(void *, uint32_t, int);
static CGError windowLevel(void *transaction, uint32_t window, int level) {
    CGError error = setLevel(transaction, window, level);
    if (level == desktopsRowLevel && DockExposeHeld()) WindowServer()->setAlpha(WindowServer()->connection(), window, 0);
    return error;
}

static CGError (*setBounds)(void *, uint32_t, CGRect, uint64_t);
static CGError lockedBounds(void *transaction, uint32_t window, CGRect bounds, uint64_t flag) {
    return setBounds(transaction, window, DockExposeHeld() ? DockExposeCardDrawn(transaction, window, bounds) : bounds, flag);
}

static CGError (*processOf)(uint32_t, pid_t *);
static CGError connectionProcess(uint32_t connection, pid_t *process) { return processOf(connection & connectionBits, process); }
static CGError (*serialOf)(uint32_t, void *);
static CGError connectionSerial(uint32_t connection, void *serial) { return serialOf(connection & connectionBits, serial); }

BOOL DockExposeShows(void) {
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
    for (NSDictionary *window in list)
        if ([window[(id)kCGWindowOwnerPID] intValue] == getpid() && [window[(id)kCGWindowLayer] intValue] == desktopsRowLevel) return YES;
    return NO;
}

// MARK: the start

/// The slot of the layout in a class's table of methods. Swift signs each slot for its address and for the method's name, so no address of a build is needed.
static uintptr_t *layoutSlot(const char *className) {
    static const uint16_t layoutName = 0xf84e;
    uintptr_t *table = (__bridge void *)objc_getClass(className);
    for (size_t i = 10; table && i < 128; i++) {
        void *method = ptrauth_strip((void *)table[i], ptrauth_key_process_independent_code);
        if (method && (uintptr_t)ptrauth_sign_unauthenticated(method, ptrauth_key_process_independent_code, ptrauth_blend_discriminator(&table[i], layoutName)) == table[i]) return &table[i];
    }
    return NULL;
}

static Layout replaceLayout(uintptr_t *slot, Layout replacement) {
    static const uint16_t layoutName = 0xf84e;
    void *method = ptrauth_strip((void *)*slot, ptrauth_key_process_independent_code);
    *slot = (uintptr_t)ptrauth_sign_unauthenticated(ptrauth_strip((void *)replacement, ptrauth_key_function_pointer), ptrauth_key_process_independent_code, ptrauth_blend_discriminator(slot, layoutName));
    return (Layout)ptrauth_sign_unauthenticated(method, ptrauth_key_function_pointer, 0);
}

static BOOL findFields(void) {
    field.windows = offsetOf(controllerClass, "transformedWindows");
    field.stage = offsetOf(controllerClass, "stageFrame");
    field.highlight = offsetOf(controllerClass, "_windowHighlight");
    field.title = offsetOf(controllerClass, "_windowTitleOverlay");
    field.clusters = offsetOf(groupedClass, "_clusters");
    field.icons = offsetOf(groupedClass, "_appIconWindows");
    field.connection = offsetOf("WAWindow", "_cid");
    return field.windows && field.stage && field.highlight && field.title && field.clusters && field.icons && field.connection;
}

static void guardGesture(void) {
    Class expose = objc_getClass("_TtC8DockCore8WVExpose");
    SEL selector = sel_getUid("fluidGestureStart:");
    Method method = class_getInstanceMethod(expose, selector);
    if (!method) return;
    BOOL (*start)(id, SEL, id) = (void *)method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^BOOL(id self, id event) {
        return DockExposeGestureMayStart && !DockExposeGestureMayStart() ? NO : start(self, selector, event);
    }));
}

BOOL DockExposeDraws(void) { return objc_getClass(controllerClass) != Nil; }

BOOL DockExposeStart(void) {
    if (!findFields()) { os_log_error(exposeLog(), "a field was not found"); return NO; }
    uintptr_t *plain = layoutSlot(controllerClass), *grouped = layoutSlot(groupedClass);
    if (!plain || !grouped) { os_log_error(exposeLog(), "the layouts are not where they are known to be"); return NO; }
    if (!DockRebind("SLSTransactionSetMenuBarSystemOverrideAlpha", (void *)menuBarAlpha, (void **)&setMenuBarAlpha)
        || !DockRebind("SLSTransactionSetWindowSystemAlpha", (void *)systemAlpha, (void **)&setSystemAlpha)
        || !DockRebind("SLSTransactionSetWindowLevel", (void *)windowLevel, (void **)&setLevel)
        || !DockRebind("SLSTransactionSetWindowLockedBounds", (void *)lockedBounds, (void **)&setBounds)
        || !DockRebind("CGSConnectionGetPID", (void *)connectionProcess, (void **)&processOf)
        || !DockRebind("CGSGetConnectionPSN", (void *)connectionSerial, (void **)&serialOf)) { os_log_error(exposeLog(), "a call of the Dock was not found"); return NO; }
    BOOL cards = DockExposeCardsStart(^(BOOL hidden) {
        for (int i = 0; i < controllerCount; i++) {
            void *controller = swift_weakLoadStrong(&controllers[i]);
            if (!controller) continue;
            [CATransaction begin];
            CATransaction.disableActions = YES;
            ((__bridge CALayer *)FIELD(controller, highlight)).hidden = hidden;
            [CATransaction commit];
            swift_release(controller);
        }
    });
    if (!cards) { os_log_error(exposeLog(), "the cards cannot be reached"); return NO; }
    if (!hearOfLabels()) { os_log_error(exposeLog(), "the icons cannot be told of"); return NO; }
    if (!standInZone("frame") || !standInZone("systemFrame")) { os_log_error(exposeLog(), "a window's frame cannot be asked for"); return NO; }
    plainLayout = replaceLayout(plain, enterPlain);
    groupedLayout = replaceLayout(grouped, enterGrouped);
    guardGesture();
    notify_post("dev.paneflip.dockPayload.exposeStarted");   // the app listens to this Dock (`DockMissionControlWatcher`)
    return YES;
}
