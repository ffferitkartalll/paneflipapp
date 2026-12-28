// Runs inside the Dock. Draws the windows the app lists in the warp file moved and cut off (`SLSSetWindowWarp`), or moves them there, while the layout scrolls, all of them in one go, so they
// move together at the display's refresh; a warped window stays where it is until the app puts it in its new place. Every warp is cleared when the
// owner file no longer names a running process. It also shows one zone in Mission Control: the other windows leave the screens while it is open.
#import <objc/message.h>
#import <objc/runtime.h>
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#import <libproc.h>
#import <os/log.h>
#import "DockExpose.h"
#import "DockZoneGroups.h"
#include <unistd.h>
#include <sys/stat.h>
#include <notify.h>

typedef int (*MainConnectionIDFunction)(void);
typedef CGError (*SetWindowWarpFunction)(int, uint32_t, int, int, const float *);
typedef CGError (*MoveWindowFunction)(int, uint32_t, CGPoint *);
typedef CGError (*UpdatesFunction)(int);
typedef CGError (*OrderWindowFunction)(int, uint32_t, int, uint32_t);
typedef CFTypeRef (*TransactionCreateFunction)(int);
typedef void (*TransactionSetWindowWarpFunction)(CFTypeRef, uint32_t, int, int, const float *);
typedef CGError (*TransactionCommitFunction)(CFTypeRef, int);

static const int64_t tickNanoseconds = 500 * NSEC_PER_MSEC;

static MainConnectionIDFunction mainConnectionID;
static SetWindowWarpFunction setWindowWarp;
static MoveWindowFunction moveWindow;
static OrderWindowFunction orderWindow;
static UpdatesFunction disableUpdate;
static UpdatesFunction reenableUpdate;
static TransactionCreateFunction transactionCreate;
static TransactionSetWindowWarpFunction transactionSetWindowWarp;
static TransactionCommitFunction transactionCommit;
/// The transaction the warps of one frame go in, when the system has them: the window server takes them all in one message and shows them in the same frame.
static CFTypeRef transaction;
/// The warps drawn last, kept for the landing (`landWarps`).
static NSData *lastWarps;

static dispatch_queue_t queue;
static dispatch_source_t timer;
/// The windows that carry a warp now (`applyWarps`): all of them are cleared when the owner ends.
static NSMutableSet<NSNumber *> *warped;
static pid_t owner;
/// New windows held at their waiting place until the app slides them in (`holdArrival`): all go when the owner ends.
static NSMutableSet<NSNumber *> *held;
static NSSet<NSNumber *> *listed;   // the hidden file as last read

static NSString *supportDirectory(void) {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock"];
}
static NSString *ownerFile(void) {
    return [supportDirectory() stringByAppendingPathComponent:@"owner"];
}
static NSString *warpFile(void) {
    return [supportDirectory() stringByAppendingPathComponent:@"warp"];
}
static NSString *loadedFile(void) {
    return [supportDirectory() stringByAppendingPathComponent:@"loaded"];
}

/// Tells the app which Dock and which build of this file is running, so the app can tell an old payload (a Dock keeps the first one it loaded) from the current one.
static void writeLoaded(void) {
    Dl_info info;
    struct stat st;
    if (!dladdr((void *)writeLoaded, &info) || stat(info.dli_fname, &st) != 0) return;
    NSString *text = [NSString stringWithFormat:@"%d %ld\n", getpid(), (long)st.st_mtimespec.tv_sec];
    [text writeToFile:loadedFile() atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static os_log_t payloadLog(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("PaneFlip", "dockPayload"); });
    return log;
}

/// Reads the process the warps are drawn for. Its path must still be the one the file names, so a reused process identifier is harmless.
static BOOL readOwner(void) {
    owner = 0;
    NSString *text = [NSString stringWithContentsOfFile:ownerFile() encoding:NSUTF8StringEncoding error:nil];
    if (!text) return NO;
    NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"];
    if (lines.count < 2) return NO;
    pid_t pid = (pid_t)lines[0].intValue;
    NSString *path = lines[1];
    if (pid <= 0 || path.length == 0) return NO;
    char actual[PROC_PIDPATHINFO_MAXSIZE] = {0};
    if (proc_pidpath(pid, actual, sizeof(actual)) <= 0) return NO;
    char actualResolved[PATH_MAX] = {0};
    if (!realpath(actual, actualResolved)) return NO;
    char resolved[PATH_MAX] = {0};
    if (!realpath(path.fileSystemRepresentation, resolved)) return NO;
    if (strcmp(actualResolved, resolved) != 0) return NO;
    owner = pid;
    return YES;
}

// MARK: Warps

/// What the app writes to the warp file (`DockPayloadWarps`): the sequence number twice (a read that tore shows two different numbers), the count, and one entry per window,
/// all native-endian 32-bit values. `size` is the window's own size, `target` where the whole window is drawn (scaled), `clip` the only area it may show in, all in global
/// points with the origin at the top left, as the app's Accessibility coordinates.
typedef struct { uint32_t wid; float w, h; float tx, ty, tw, th; float cx, cy, cw, ch; } WarpEntry;
typedef struct { uint32_t sequence; uint32_t count; } WarpHeader;
static const uint32_t maxWarps = 64;
static uint32_t lastWarpSequence;

static CGError setWarp(int connection, uint32_t wid, int width, int height, const float *mesh) {
    if (!transaction) return setWindowWarp(connection, wid, width, height, mesh);
    transactionSetWindowWarp(transaction, wid, width, height, mesh);   // reports nothing: the commit takes it or not
    return kCGErrorSuccess;
}

static void clearWarp(int connection, uint32_t wid) {
    setWarp(connection, wid, 0, 0, NULL);
}

static void releaseHeld(uint32_t wid) {
    if (![held containsObject:@(wid)]) return;
    [held removeObject:@(wid)];
    setWarp(mainConnectionID(), wid, 0, 0, NULL);
}

static void clearAllWarps(void) {
    listed = nil;
    for (NSNumber *wid in held.allObjects) releaseHeld(wid.unsignedIntValue);
    if (warped.count == 0) return;
    int connection = mainConnectionID();
    for (NSNumber *wid in warped) clearWarp(connection, wid.unsignedIntValue);
    [warped removeAllObjects];
    lastWarpSequence = 0;
}

/// A 2x2 mesh that draws the part of the window inside `clip`: the corners of the visible part, in the window's own points and in global points (a part of at least one
/// point on each side, so the cell is never flat).
static BOOL warpWindow(int connection, const WarpEntry *e) {
    if (e->w <= 0 || e->h <= 0 || e->tw <= 0 || e->th <= 0) return NO;
    float left = fmaxf(e->tx, e->cx), top = fmaxf(e->ty, e->cy);
    float right = fminf(e->tx + e->tw, e->cx + e->cw), bottom = fminf(e->ty + e->th, e->cy + e->ch);
    if (right - left < 1 || bottom - top < 1) return NO;
    float sx = e->w / e->tw, sy = e->h / e->th;
    float l0 = (left - e->tx) * sx, l1 = (right - e->tx) * sx, t0 = (top - e->ty) * sy, t1 = (bottom - e->ty) * sy;
    const float mesh[4][4] = {   // local x, local y, global x, global y, row by row (the corners are exact: a nudge of a hundredth made the window a point larger)
        { l0, t0, left, top }, { l1, t0, right, top },
        { l0, t1, left, bottom }, { l1, t1, right, bottom },
    };
    return setWarp(connection, e->wid, 2, 2, &mesh[0][0]) == kCGErrorSuccess;
}

/// A window that would show on this display only is moved there for real instead of drawn there: the window server moves several windows at the display's
/// refresh where it draws only three or four warped ones that fast. One that would reach another display keeps its warp, which cuts it off at the clip.
static BOOL moveWindowThere(int connection, const WarpEntry *e) {
    if (!moveWindow || e->tw != e->w || e->th != e->h) return NO;
    uint32_t displays = 0;
    if (CGGetDisplaysWithRect(CGRectMake(e->tx, e->ty, e->tw, e->th), 0, NULL, &displays) != kCGErrorSuccess || displays > 1) return NO;
    CGPoint origin = CGPointMake(e->tx, e->ty);
    return moveWindow(connection, e->wid, &origin) == kCGErrorSuccess;
}

/// The app wrote the warp file and posted the notification: the windows listed there are drawn as asked (one connection: the window server shows them
/// together); the ones that are not listed any more are cleared.
static void applyWarps(void) {
    @autoreleasepool {
        if (owner == 0) { clearAllWarps(); return; }
        uint64_t began = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
        NSData *data = [NSData dataWithContentsOfFile:warpFile()];
        WarpHeader head, tail;
        if (data.length < sizeof(WarpHeader) * 2) return;
        memcpy(&head, data.bytes, sizeof head);
        if (head.count > maxWarps || data.length != sizeof(WarpHeader) + head.count * sizeof(WarpEntry) + sizeof(WarpHeader)) return;
        memcpy(&tail, (const char *)data.bytes + data.length - sizeof tail, sizeof tail);
        if (head.sequence != tail.sequence || head.sequence == lastWarpSequence) return;   // torn, or already applied
        uint32_t skipped = lastWarpSequence ? head.sequence - lastWarpSequence - 1 : 0;
        lastWarpSequence = head.sequence;
        int connection = mainConnectionID();
        NSMutableSet<NSNumber *> *now = [NSMutableSet set];
        if (transactionCreate && transactionSetWindowWarp && transactionCommit) transaction = transactionCreate(connection);
        for (uint32_t i = 0; i < head.count; i++) {
            WarpEntry entry;
            memcpy(&entry, (const char *)data.bytes + sizeof(WarpHeader) + i * sizeof entry, sizeof entry);
            [held removeObject:@(entry.wid)];   // the app's warps have it now
            if (moveWindowThere(connection, &entry)) { if (![warped containsObject:@(entry.wid)]) clearWarp(connection, entry.wid); continue; }   // a warp it had is cleared below
            if (warpWindow(connection, &entry)) [now addObject:@(entry.wid)];
            else clearWarp(connection, entry.wid);
        }
        for (NSNumber *wid in warped) if (![now containsObject:wid]) clearWarp(connection, wid.unsignedIntValue);
        if (transaction) {
            transactionCommit(transaction, 0);
            CFRelease(transaction);
            transaction = NULL;
        }
        [warped setSet:now];
        lastWarps = data;
        uint64_t ended = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
        os_log_debug(payloadLog(), "warp %u at %llu took %llu us, %u windows, %lu drawn, %u skipped", head.sequence, began / 1000, (ended - began) / 1000, head.count, (unsigned long)now.count, skipped);
    }
}

/// The scroll lands: every warped window is put where it was drawn and its warp taken off, all in one update of the screen, so no window is ever drawn anywhere
/// else. The apps' own moves that follow find their windows in place already.
static void landWarps(void) {
    @autoreleasepool {
        applyWarps();   // the last frame, if it has not been drawn yet
        if (owner == 0 || !moveWindow || lastWarps.length < sizeof(WarpHeader) * 2) { clearAllWarps(); return; }
        WarpHeader head;
        memcpy(&head, lastWarps.bytes, sizeof head);
        int connection = mainConnectionID();
        int moved = 0;
        if (disableUpdate) disableUpdate(connection);
        for (uint32_t i = 0; i < head.count; i++) {
            WarpEntry e;
            memcpy(&e, (const char *)lastWarps.bytes + sizeof(WarpHeader) + i * sizeof e, sizeof e);
            CGPoint origin = CGPointMake(e.tx, e.ty);
            if (moveWindow(connection, e.wid, &origin) == kCGErrorSuccess) moved++;
            clearWarp(connection, e.wid);
        }
        for (NSNumber *wid in warped) clearWarp(connection, wid.unsignedIntValue);
        if (reenableUpdate) reenableUpdate(connection);
        [warped removeAllObjects];
        lastWarps = nil;
        os_log_info(payloadLog(), "landed %d of %u windows", moved, head.count);
    }
}

// MARK: Arrivals

typedef void (*NotifyProc)(uint32_t, void *, size_t, void *, int);
static CGError (*getWindowBounds)(int, uint32_t, CGRect *);
static CGError (*getWindowOwner)(int, uint32_t, int *);
static CGError (*getConnectionPID)(int, pid_t *);
static CGError (*getWindowLevel)(int, uint32_t, int *);
/// The app's word on whose new windows wait where (the arrivals file: bundle identifier, x, y per line).
static NSDictionary<NSString *, NSValue *> *arrivals;
/// Window numbers only grow: one at or below this was there before (the event also comes when a window changes desktop).
static uint32_t newestWindow;
static int arrivedToken, releaseToken;
/// Apps kept to the desktop their zone is on while they start or are in front (`watchLaunches`), by process.
static NSMutableSet<NSNumber *> *bound;
static CGError (*assignProcess)(int, pid_t, uint64_t);

/// The window server keeps a process bound when the Dock that bound it is gone: the bound ones are on disk for the next Dock to let go.
static void saveBound(void) {
    [[bound.allObjects componentsJoinedByString:@"\n"] writeToFile:[supportDirectory() stringByAppendingPathComponent:@"bound"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static void unbind(pid_t pid) {
    if (![bound containsObject:@(pid)]) return;
    [bound removeObject:@(pid)];
    assignProcess(mainConnectionID(), pid, 0);
    saveBound();
}

static NSString *arrivalsFile(void) {
    return [supportDirectory() stringByAppendingPathComponent:@"arrivals"];
}

static void readArrivals(void) {
    NSMutableDictionary *now = [NSMutableDictionary dictionary];
    NSString *text = [NSString stringWithContentsOfFile:arrivalsFile() encoding:NSUTF8StringEncoding error:nil];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
        if (words.count == 3) now[words[0]] = [NSValue valueWithPoint:NSMakePoint(words[1].doubleValue, words[2].doubleValue)];
    }
    arrivals = now;
}

static void drawAtPlace(int connection, uint32_t wid, NSPoint at, CGRect frame) {
    float x = at.x, y = at.y, h = frame.size.height;
    const float mesh[4][4] = { { 0, 0, x, y }, { 1, 0, x + 1, y }, { 0, h, x, y + h }, { 1, h, x + 1, y + h } };
    if (setWindowWarp(connection, wid, 2, 2, &mesh[0][0]) == kCGErrorSuccess) [held addObject:@(wid)];
}

/// The windows of hidden apps the app wants drawn at their waiting places (the hidden file: window, x, y per line): held while they are out of sight, with
/// no time limit, so that unhiding never shows one in its zone. Only a newly listed one is drawn (one the app's warps took stays theirs); one no longer listed is let go.
static void readHidden(void) {
    NSMutableSet<NSNumber *> *now = [NSMutableSet set];
    NSString *text = [NSString stringWithContentsOfFile:[supportDirectory() stringByAppendingPathComponent:@"hidden"] encoding:NSUTF8StringEncoding error:nil];
    int connection = mainConnectionID();
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
        if (words.count != 3) continue;
        uint32_t wid = (uint32_t)words[0].longLongValue;
        CGRect frame = CGRectZero;
        [now addObject:@(wid)];
        if (owner && ![listed containsObject:@(wid)] && !getWindowBounds(connection, wid, &frame))
            drawAtPlace(connection, wid, NSMakePoint(30000, words[2].doubleValue), frame);   // off every display: unhiding moves a window waiting at an edge fully onto it, and the strip goes along
    }
    for (NSNumber *wid in listed) if (![now containsObject:wid]) releaseHeld(wid.unsignedIntValue);
    listed = now;
}

// MARK: Restores from the Dock

/// `-[DOCKWindowTile doAction:fromKeyboard:]`: a minimized window's tile is clicked. Held for the windows the app listed until it has parked the window of
/// the zone this one returns to, or for `restorePatience` without an answer; then the click is carried out. It is held here, before the Dock asks anything of
/// anyone: a restore already under way (the event the app's own asking sends) does not survive being put off. Everything here is on the Dock's main thread.
typedef BOOL (*TileActionFunction)(id, SEL, uint64_t, BOOL);
static TileActionFunction originalTileAction;
static NSSet<NSNumber *> *minimized;
static uint32_t pendingWindow;
static void (^pendingRestore)(void);
static int restoringToken;
static const int64_t restorePatience = 600 * NSEC_PER_MSEC;

static BOOL tileAction(id tile, SEL selector, uint64_t action, BOOL fromKeyboard) {
    uint32_t wid = ((uint32_t (*)(id, SEL))objc_msgSend)(tile, sel_registerName("wid"));
    if (!owner || ![minimized containsObject:@(wid)]) return originalTileAction(tile, selector, action, fromKeyboard);
    if (pendingRestore) {
        if (pendingWindow == wid) return YES;   // clicked again while held
        pendingRestore();
    }
    __block BOOL done = NO;
    void (^go)(void) = ^{
        if (done) return;
        done = YES;
        pendingRestore = nil;
        originalTileAction(tile, selector, action, fromKeyboard);
    };
    pendingRestore = go;
    pendingWindow = wid;
    notify_set_state(restoringToken, wid);
    notify_post("dev.paneflip.dockPayload.restoring");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, restorePatience), dispatch_get_main_queue(), go);
    return YES;
}

static void watchRestores(void) {
    Class tile = objc_getClass("DOCKWindowTile");
    Method method = class_getInstanceMethod(tile, sel_registerName("doAction:fromKeyboard:"));
    if (!method || !class_getInstanceMethod(tile, sel_registerName("wid")) || strcmp(method_getTypeEncoding(method), "B28@0:8Q16B24")) return;   // another Dock: not hooked
    notify_register_check("dev.paneflip.dockPayload.restoring", &restoringToken);
    static int listToken, goToken;
    notify_register_dispatch("dev.paneflip.dockPayload.minimized", &listToken, dispatch_get_main_queue(), ^(int token) {
        NSString *text = [NSString stringWithContentsOfFile:[supportDirectory() stringByAppendingPathComponent:@"minimized"] encoding:NSUTF8StringEncoding error:nil];
        NSMutableSet<NSNumber *> *now = [NSMutableSet set];
        for (NSString *line in [text componentsSeparatedByString:@"\n"]) if (line.longLongValue > 0) [now addObject:@((uint32_t)line.longLongValue)];
        minimized = now;
    });
    notify_register_dispatch("dev.paneflip.dockPayload.restore", &goToken, dispatch_get_main_queue(), ^(int token) { if (pendingRestore) pendingRestore(); });
    originalTileAction = (TileActionFunction)method_setImplementation(method, (IMP)tileAction);
}

/// A window was just made, or the app says one its app had closed is coming back; before it is on the screen: one of an app the app listed is drawn with one point of it at the waiting place, so its first
/// frame is not where its app puts it. The app hears of it and slides it in; one it does not take is let go.
static void holdArrival(uint32_t wid) {
    if (!owner || !arrivals.count) return;
    int connection = mainConnectionID(), of = 0, level = -1;
    pid_t pid = 0;
    CGRect frame = CGRectZero;
    if (getWindowOwner(connection, wid, &of) || getConnectionPID(of, &pid) || pid == owner) return;
    if (getWindowLevel(connection, wid, &level) || level != 0 || getWindowBounds(connection, wid, &frame)) return;
    if (frame.size.width < 200 || frame.size.height < 200) return;   // palettes and the like
    NSString *bundle = [NSRunningApplication runningApplicationWithProcessIdentifier:pid].bundleIdentifier;
    NSValue *place = bundle ? arrivals[bundle] : nil;
    if (!place) return;
    drawAtPlace(connection, wid, place.pointValue, frame);
    if (![held containsObject:@(wid)]) return;
    notify_set_state(arrivedToken, (uint64_t)wid << 32 | (uint32_t)pid);
    notify_post("dev.paneflip.dockPayload.arrived");
    // The app's answer comes well within this; without one the window shows where its app put it.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC), queue, ^{ releaseHeld(wid); });
}

static void windowMade(uint32_t event, void *data, size_t length, void *context, int connection) {
    if (length < 12) return;
    uint32_t wid;
    memcpy(&wid, (const char *)data + 8, sizeof wid);
    dispatch_async(queue, ^{   // nothing is asked on the Dock's main thread
        if (wid <= newestWindow) return;
        newestWindow = wid;
        holdArrival(wid);
    });
}

static uint64_t (*currentSpaceOf)(int, CFStringRef);
static int (*spaceTypeOf)(int, uint64_t);

/// The display of the app's zones (the groups file), or of its waiting place when it has no group; 0 when its zones are on several.
static CGDirectDisplayID zoneDisplay(NSString *bundle, NSPoint place, NSString **name) {
    NSMutableSet<NSString *> *of = [NSMutableSet set];
    NSString *text = [NSString stringWithContentsOfFile:[supportDirectory() stringByAppendingPathComponent:@"groups"] encoding:NSUTF8StringEncoding error:nil];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
        if (words.count == 4 && [words[3] isEqualToString:bundle]) [of addObject:words[0]];
    }
    if (of.count > 1) return 0;
    uint32_t count = 0;
    CGDirectDisplayID displays[16];
    if (of.count ? CGGetActiveDisplayList(16, displays, &count) : CGGetDisplaysWithPoint(place, 1, displays, &count)) return 0;
    for (uint32_t i = 0; i < count; i++) {
        CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(displays[i]);
        if (!uuid) continue;
        NSString *text = CFBridgingRelease(CFUUIDCreateString(NULL, uuid));
        CFRelease(uuid);
        if (!of.count || [of containsObject:text]) { *name = text; return displays[i]; }
    }
    return 0;
}

/// Binding an app to a desktop takes its windows there: an app with a window on another display is left alone.
static BOOL hasWindowElsewhere(pid_t pid, CGDirectDisplayID display) {
    CGRect home = CGDisplayBounds(display);
    for (NSDictionary *window in CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID))) {
        if ([window[(id)kCGWindowOwnerPID] intValue] != pid || [window[(id)kCGWindowLayer] intValue] != 0) continue;
        CGRect frame = CGRectZero;
        CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds], &frame);
        if (frame.size.width < 200 || frame.size.height < 200) continue;
        uint32_t count = 0;
        CGDirectDisplayID under = 0;
        if (!CGGetDisplaysWithPoint(CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)), 1, &under, &count) && count && under != display && !CGRectIntersectsRect(frame, home)) return YES;
    }
    return NO;
}

static void bindApp(NSRunningApplication *app) {
    pid_t pid = app.processIdentifier;
    NSString *bundle = app.bundleIdentifier, *name = nil;
    NSValue *place = bundle ? arrivals[bundle] : nil;
    if (!owner || !place || pid <= 0) return;
    CGDirectDisplayID display = zoneDisplay(bundle, place.pointValue, &name);
    if (!display || hasWindowElsewhere(pid, display)) { unbind(pid); return; }
    int connection = mainConnectionID();
    uint64_t space = currentSpaceOf(connection, (__bridge CFStringRef)name);
    if (!space || spaceTypeOf(connection, space) != 0 || assignProcess(connection, pid, space)) return;   // not to a full screen app's space
    [bound addObject:@(pid)];
    saveBound();
}

static void unbindAll(void) {
    for (NSNumber *pid in bound.allObjects) unbind(pid.intValue);
}

/// The end of the owner is heard at once, not at the timer's next look: the Dock is restarted right after it, and an app must not stay bound.
static void watchOwnerEnd(void) {
    static dispatch_source_t source;
    static pid_t watched;
    if (!owner || owner == watched) return;
    if (source) dispatch_source_cancel(source);
    watched = owner;
    source = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, watched, DISPATCH_PROC_EXIT, queue);
    dispatch_source_set_event_handler(source, ^{
        owner = 0;
        unbindAll();
        dispatch_async(dispatch_get_main_queue(), ^{ DockZoneGroupsGoodbye(); });   // the Dock goes off the screen at once; the watcher restarts it
    });
    dispatch_resume(source);
}

/// A new window is heard of only after it may already be on the screen, where its app put it: on another display than its zone's it would show there for some
/// frames before it is held. So an app is kept to the desktop its zone is on while it starts and while it is in front, and its windows are made on that display.
static void watchLaunches(void *skyLight) {
    assignProcess = dlsym(skyLight, "SLSProcessAssignToSpace");
    currentSpaceOf = dlsym(skyLight, "SLSManagedDisplayGetCurrentSpace");
    spaceTypeOf = dlsym(skyLight, "SLSSpaceGetType");
    if (!assignProcess || !currentSpaceOf || !spaceTypeOf) return;
    bound = [NSMutableSet set];
    NSString *left = [NSString stringWithContentsOfFile:[supportDirectory() stringByAppendingPathComponent:@"bound"] encoding:NSUTF8StringEncoding error:nil];
    for (NSString *line in [left componentsSeparatedByString:@"\n"]) if (line.intValue > 0) [bound addObject:@(line.intValue)];
    unbindAll();
    NSNotificationCenter *center = NSWorkspace.sharedWorkspace.notificationCenter;
    void (^on)(NSNotificationName, void (^)(NSRunningApplication *)) = ^(NSNotificationName name, void (^then)(NSRunningApplication *)) {
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
            dispatch_async(queue, ^{ then(app); });
        }];
    };
    on(NSWorkspaceWillLaunchApplicationNotification, ^(NSRunningApplication *app) {
        bindApp(app);
        // One that does not come to the front is let go all the same.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), queue, ^{ if (!app.active) unbind(app.processIdentifier); });
    });
    on(NSWorkspaceDidActivateApplicationNotification, ^(NSRunningApplication *app) { bindApp(app); });
    on(NSWorkspaceDidDeactivateApplicationNotification, ^(NSRunningApplication *app) { unbind(app.processIdentifier); });
    on(NSWorkspaceDidTerminateApplicationNotification, ^(NSRunningApplication *app) { [bound removeObject:@(app.processIdentifier)]; });
    on(NSWorkspaceActiveSpaceDidChangeNotification, ^(NSRunningApplication *ignored) {
        unbindAll();
        NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
        if (front) bindApp(front);
    });
}

static void watchArrivals(void *skyLight) {
    getWindowBounds = dlsym(skyLight, "SLSGetWindowBounds");
    getWindowOwner = dlsym(skyLight, "SLSGetWindowOwner");
    getConnectionPID = dlsym(skyLight, "SLSConnectionGetPID");
    getWindowLevel = dlsym(skyLight, "SLSGetWindowLevel");
    CGError (*registerProc)(NotifyProc, uint32_t, void *) = dlsym(skyLight, "SLSRegisterNotifyProc");
    if (!getWindowBounds || !getWindowOwner || !getConnectionPID || !getWindowLevel || !registerProc) return;
    for (NSDictionary *window in CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID))) {
        newestWindow = MAX(newestWindow, [window[(id)kCGWindowNumber] unsignedIntValue]);
    }
    static int arrivalsToken;
    notify_register_dispatch("dev.paneflip.dockPayload.arrivals", &arrivalsToken, queue, ^(int token) { readArrivals(); });
    notify_register_check("dev.paneflip.dockPayload.arrived", &arrivedToken);
    notify_register_dispatch("dev.paneflip.dockPayload.release", &releaseToken, queue, ^(int token) {
        uint64_t state = 0;
        if (notify_get_state(token, &state) == NOTIFY_STATUS_OK) releaseHeld((uint32_t)state);
    });
    static int holdToken;
    notify_register_dispatch("dev.paneflip.dockPayload.hold", &holdToken, queue, ^(int token) {
        uint64_t state = 0;
        if (notify_get_state(token, &state) == NOTIFY_STATUS_OK) holdArrival((uint32_t)state);
    });
    static int hiddenToken;
    notify_register_dispatch("dev.paneflip.dockPayload.hidden", &hiddenToken, queue, ^(int token) { readHidden(); });
    readArrivals();
    watchLaunches(skyLight);
    dispatch_async(dispatch_get_main_queue(), ^{ registerProc(windowMade, 1325, NULL); });   // 1325: a window was made
}

// MARK: Zone Mission Control

/// The page WindowManager reads the area from (`PaneFlipWindowManagerLoader`), mapped into this Dock: on, the zone's frame (top-left origin), at +0x1100 the displays left out of Mission Control and at +0x1180 their desktops on
/// the screens (0 ends the list), then at
/// +0x100 the windows of the other displays, which keep their alpha. At +0x30 the colour WindowManager made for the frame of the card under the
/// pointer, at +0x38 its red, green, blue and alpha (sRGB): the app's colour, from the zone's third line. The loader's gate (`gestureCode`) keeps at
/// +0x58 whether the gesture going on is let through and at +0x60 the time of its last call, and calls `notify_post` (its address at +0x68) with the
/// name at +0x78 when a gesture begins while the area is off: the zone the app readied is then held, and the rest of the gesture goes through. At
/// +0xa0 the loader's `cardCaptureCode` keeps the contexts of the four newest monitors that light a card. The gate does so only while +0x70 is 1
/// (`readZoneOnly`: the app's three and four fingers method); at 0 every gesture is the system's own. At +0x2000 the zones of the layout's Mission
/// Control (how many, then each one's x, y, width, height), which the loader's `ZoneLayoutCode.c` lays the windows out in; none for a single zone's.
/// At +0x2808 that code counts the windows it told by their frames; at +0x280c how many are listed, then where each stands and its zone.
/// A layout's zone farther right than this is the one of a display's clear window (`LayoutMissionControl.markPlace` less any scroll).
static const double markFrom = 50000, markStep = 2000;
enum { markCapacity = 16 };
enum { untouchedCapacity = 1000, zoneCapacity = 64, windowCapacity = 128, leftOutLimit = 16 };
typedef struct {
    uint32_t on; uint32_t unusedAt4; double x, y, width, height; uint64_t unusedAt0x28;
    uint64_t color; double red, green, blue, alpha;
    uint32_t gesture;
    uint32_t unused0;
    uint64_t gestureAt;
    uint64_t gesturePost; uint32_t zoneOnly, unused; char gestureName[0x28];   // (written by the loader)
    uint64_t cardContext[4]; char unusedToList[0x40];
    uint32_t untouchedCount; uint32_t untouched[untouchedCapacity];
    char unusedToLeftOut[0x1100 - 0x104 - untouchedCapacity * 4];
    uint32_t leftOutCount, leftOut[leftOutLimit];
    char unusedToSpaces[0x1180 - 0x1104 - leftOutLimit * 4];
    uint64_t leftOutSpaces[leftOutLimit + 1];   // their desktops on the screens, 0 ends
    char unusedToZones[0x2000 - 0x1180 - (leftOutLimit + 1) * 8];
    uint32_t zoneCount, unused2; double zones[zoneCapacity][4];
    uint32_t matched, windowCount; struct { float x, y, w, h; uint32_t zone; } windows[windowCapacity];
} ZoneArea;
// At +0x3a48 of the same page, the flagged windows of the layout (`ZoneLayoutCode.h`): how many, then each one with its zone's number plus one; then where the
// mark of each display was at WindowManager's last layout of it, in sixteenths of a point.
enum { taggedCapacity = 128, taggedAt = 0x3a48 };
typedef struct { uint32_t count, unused; struct { uint32_t window, tag; } windows[taggedCapacity]; int32_t laidAt[markCapacity]; } TaggedWindows;
_Static_assert(__builtin_offsetof(ZoneArea, zoneCount) == 0x2000 && __builtin_offsetof(ZoneArea, zones) == 0x2008, "the loader's zone codes read +0x2000 and +0x2008");
_Static_assert(__builtin_offsetof(ZoneArea, matched) == 0x2808 && __builtin_offsetof(ZoneArea, windows) == 0x2810 && sizeof(ZoneArea) <= 0x3218, "the loader's zone code reads +0x2808 on");
_Static_assert(__builtin_offsetof(ZoneArea, untouchedCount) == 0x100, "the loader's alpha code reads the list at +0x100");
_Static_assert(__builtin_offsetof(ZoneArea, gesture) == 0x58 && __builtin_offsetof(ZoneArea, gestureAt) == 0x60, "the loader's gate keeps +0x58 and +0x60");
_Static_assert(__builtin_offsetof(ZoneArea, gesturePost) == 0x68 && __builtin_offsetof(ZoneArea, gestureName) == 0x78, "the loader writes the gate's call at +0x68 and +0x78");
_Static_assert(__builtin_offsetof(ZoneArea, zoneOnly) == 0x70, "the loader's gate reads +0x70");
_Static_assert(__builtin_offsetof(ZoneArea, cardContext) == 0xa0, "the loader's card codes keep +0xa0");
_Static_assert(__builtin_offsetof(ZoneArea, color) == 0x30 && __builtin_offsetof(ZoneArea, red) == 0x38, "the loader's colour code reads +0x30 and +0x38");
/// The page that keeps windows out of Mission Control while they stay on the screens (`keepCode` of the loader), mapped into this Dock: skip, keep, and
/// the windows front to back, each with its entry: bit 0 (`keptOut`) has it heard as ordered out while skip is on, any bit (`keptInSight` too) puts it
/// back into the screens' list while keep is on. At +0x1000 the loader's addresses; the loader's code writes the marker window to `heard` when
/// WindowManager hears it ordered.
enum { keptCapacity = 400, keptOut = 3, keptInSight = 2 };
typedef struct {
    uint32_t skip, keep, count, unused;
    struct { uint32_t window, kept; } windows[keptCapacity];
    uint8_t unusedToCalls[0x1000 - 16 - keptCapacity * 8];
    uint64_t calls[16];   // (written by the loader)
    uint32_t marker, heard;
} KeptWindows;
_Static_assert(__builtin_offsetof(KeptWindows, calls) == 0x1000, "the loader writes its addresses at +0x1000");
_Static_assert(__builtin_offsetof(KeptWindows, marker) == 0x1080 && __builtin_offsetof(KeptWindows, heard) == 0x1084, "the loader's keeping code reads +0x1080 and writes +0x1084");
typedef void (*DockNotificationFunction)(CFStringRef, void *);
typedef CGError (*SetWindowAlphaFunction)(int, uint32_t, float);
typedef uint64_t (*CurrentSpaceFunction)(int, CFStringRef);
typedef CFArrayRef (*ManagedDisplaySpacesFunction)(int);
typedef CFArrayRef (*SpacesForWindowsFunction)(int, int, CFArrayRef);
typedef CFArrayRef (*CaptureWindowsFunction)(int, uint32_t *, int, uint32_t);
typedef CGError (*NewRegionFunction)(const CGRect *, CFTypeRef *);
typedef CGError (*NewWindowFunction)(int, int, float, float, CFTypeRef, uint32_t *);
typedef CGContextRef (*WindowContextFunction)(int, uint32_t, CFDictionaryRef);
typedef CGError (*SetWindowLevelFunction)(int, uint32_t, int);
typedef CGError (*SetWindowTagsFunction)(int, uint32_t, const uint64_t *, int);
typedef CGError (*ReleaseWindowFunction)(int, uint32_t);
static CaptureWindowsFunction captureWindows;
static NewRegionFunction newRegion;
static NewWindowFunction newWindow;
static WindowContextFunction windowContext;
static SetWindowLevelFunction setWindowLevel;
static SetWindowTagsFunction setWindowTags;
static ReleaseWindowFunction releaseWindow;
static CurrentSpaceFunction currentSpace;
static ManagedDisplaySpacesFunction managedDisplaySpaces;
static SpacesForWindowsFunction spacesForWindows;
static SetWindowAlphaFunction setWindowAlpha;
typedef CGError (*GetWindowAlphaFunction)(int, uint32_t, float *);
static GetWindowAlphaFunction getWindowAlpha;
static DockNotificationFunction dockNotification;

/// The pages, where the loader mapped them into this Dock (read at the start and when the loader says it shared them).
static volatile ZoneArea *areaPage;
static volatile KeptWindows *keptPage;
/// What the app wrote for the zone it readies for the gesture (nil for none), and for the zone held now (nil for none): its frame, its windows, its colour.
static NSString *preparedZone, *heldZone;
/// The windows the zone held now keeps out of Mission Control.
static NSSet<NSNumber *> *heldOut;
/// Where each window of the layout's zones stands: in its Mission Control on screen the window list tells where the cards are, not the windows.
static NSMutableDictionary<NSNumber *, NSDictionary *> *standing;
/// What the look at the zone held knows: its Mission Control was seen, it was asked for (and not seen since), and when it was held or asked for.
static BOOL zoneSeen, zoneAwake;
static uint64_t zoneAskedAt;
/// When WindowManager was last asked to lay the layout out again, and how often more it was for the same one.
static uint64_t layoutAskedAt;
static int layoutAsks;
/// When a finger last touched the trackpad and when the last one lifted (the app's word, `dev.paneflip.fingers`, its state 1 while a finger touches).
static uint64_t touchedAt, liftedAt;
static int fingersToken;
/// The word to the app (`dev.paneflip.dockPayload.zoneHeld`, its state 1 while a zone is held): its Mission Control keeps the zone in sight.
static int heldToken;
/// The app's word on whose the system's gesture is (`dev.paneflip.zoneOnlyGesture`, its state 1 while only a zone's Mission Control may open with it).
static int zoneOnlyToken;
static dispatch_source_t zoneWatch;
/// macOS 26: this Dock draws Mission Control itself (`DockExpose`), so there is no WindowManager to share pages with, to tell of windows or to cover wallpapers for.
static BOOL dockDraws;
/// The pictures of the other displays' wallpapers for a zone on one display (`prepareCovers`), what they were made from, and whether they are in.
static NSMutableArray<NSNumber *> *wallpaperCovers;
static NSString *coversKey;
static CGDirectDisplayID coversDisplay;
static BOOL coversShown;

/// The counter the gate keeps its times in, in ticks (24 MHz); a gesture let through may get its end this long after its last call or the lift of the
/// fingers; a Mission Control asked for (or begun by the fingers) shows within this long (it is seen once it stands still); WindowManager hears the
/// payload's orders within this long.
static const uint64_t millisecond = 24000, gestureQuiet = 250 * millisecond, showTime = 1000 * millisecond, layoutTime = 100 * millisecond;   // (`layoutTime`: a few of WindowManager's frames)
static const useconds_t hearTime = 100000;

static uint64_t now(void) {
    return __builtin_arm_rsr64("cntvct_el0");
}

static BOOL fingersDown(void) {
    uint64_t state = 0;
    return owner && fingersToken && notify_get_state(fingersToken, &state) == NOTIFY_STATUS_OK && state != 0;
}

static void setHeld(BOOL held) {
    if (!heldToken) return;
    notify_set_state(heldToken, held);
    notify_post("dev.paneflip.dockPayload.zoneHeld");
}

static NSString *areaFile(void) {
    return [supportDirectory() stringByAppendingPathComponent:@"area"];
}
static NSString *zoneFile(void) {
    return [supportDirectory() stringByAppendingPathComponent:@"zone"];
}
static NSString *preparedFile(void) {
    return [supportDirectory() stringByAppendingPathComponent:@"prepared"];
}
static NSString *keptFile(void) {
    return [supportDirectory() stringByAppendingPathComponent:@"zone-kept"];
}

/// Reads where the loader mapped the pages into this Dock: the file names this Dock's process, then the pages' addresses (area, kept windows).
static void readPages(void) {
    NSArray<NSString *> *parts = [[NSString stringWithContentsOfFile:areaFile() encoding:NSUTF8StringEncoding error:nil]
        componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL ours = parts.count >= 4 && parts[0].intValue == getpid();
    areaPage = ours ? (volatile ZoneArea *)(uintptr_t)strtoull(parts[2].UTF8String, NULL, 16) : NULL;
    keptPage = ours ? (volatile KeptWindows *)(uintptr_t)strtoull(parts[3].UTF8String, NULL, 16) : NULL;
}

/// Whether a gesture WindowManager let through may still get calls: its end must find the area on (the gate lets the first call of a gesture through
/// only then, and WindowManager would wait for an end it did not get). It may while the fingers that made it are on the trackpad (touching since
/// before the gate's last call), and for `gestureQuiet` after that call or the lift.
static BOOL gestureMayGoOn(volatile ZoneArea *area) {
    if (!area->gesture) return NO;
    uint64_t last = area->gestureAt;
    if (fingersDown() && touchedAt < last) return YES;
    return now() - MAX(last, liftedAt) < gestureQuiet;
}

/// Tells the gate whose the gesture is: at each change of the app's word, once the pages are shared, and by the timer (the app may have been read late,
/// or be gone). Not to zone only while a gesture let through may go on: after a rest of its fingers the gate would take its next call for a new one,
/// and drop it with its end (the timer tells it later).
static void readZoneOnly(void) {
    volatile ZoneArea *area = areaPage;
    if (!area) return;
    uint64_t state = 0;
    BOOL only = owner && notify_get_state(zoneOnlyToken, &state) == NOTIFY_STATUS_OK && state != 0;
    if (only && !area->zoneOnly && gestureMayGoOn(area)) return;
    area->zoneOnly = only;
}

/// The windows of the normal layer on the screens, front to back, but the app's own that are not in `asked`: they stay as they are.
static NSArray<NSNumber *> *windowsInOrder(NSSet<NSNumber *> *asked) {
    NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    for (NSDictionary *window in list) {
        if ([window[(id)kCGWindowLayer] intValue] == 0 && ([window[(id)kCGWindowOwnerPID] intValue] != owner || [asked containsObject:window[(id)kCGWindowNumber]])) [ids addObject:window[(id)kCGWindowNumber]];
    }
    return ids;
}

static BOOL missionControlShows(void) {
    if (dockDraws) return DockExposeShows();
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
    for (NSDictionary *window in list) {
        if ([window[(id)kCGWindowOwnerName] isEqual:@"WindowManager"] && [window[(id)kCGWindowName] isEqual:@"ExposeShieldWindow"]) return YES;
    }
    return NO;
}

/// The display that holds the point (top-left origin), or 0.
static CGDirectDisplayID displayAt(CGPoint point) {
    CGDirectDisplayID display;
    uint32_t count = 0;
    return CGGetDisplaysWithPoint(point, 1, &display, &count) == kCGErrorSuccess && count > 0 ? display : 0;
}

/// The desktop shown on the display, or 0.
static uint64_t spaceOn(CGDirectDisplayID display) {
    if (!currentSpace || !display) return 0;
    CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(display);
    if (!uuid) return 0;
    CFStringRef text = CFUUIDCreateString(NULL, uuid);
    CFRelease(uuid);
    uint64_t space = currentSpace(mainConnectionID(), text);
    CFRelease(text);
    return space;
}

/// The zone's frame from the first of its lines (x, y, width, height), or an empty array.
static NSArray<NSString *> *zoneFrame(NSString *zone) {
    NSArray<NSString *> *frame = [[zone componentsSeparatedByString:@"\n"].firstObject componentsSeparatedByString:@" "];
    return frame.count == 4 ? frame : @[];
}

static CGPoint zoneCentre(NSArray<NSString *> *frame) {
    return CGPointMake(frame[0].doubleValue + frame[2].doubleValue / 2, frame[1].doubleValue + frame[3].doubleValue / 2);
}

/// The name the window server's lists give the display.
static NSString *displayName(CGDirectDisplayID display) {
    CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(display);
    if (!uuid) return nil;
    NSString *name = CFBridgingRelease(CFUUIDCreateString(NULL, uuid));
    CFRelease(uuid);
    return name;
}

/// The windows on the desktops of the displays left out (a window beyond the edges stays on the desktop of its zone's display, so it is not one of them).
static NSSet<NSNumber *> *windowsOnDisplays(NSArray<NSNumber *> *leftOut, NSArray<NSNumber *> *windows) {
    NSMutableSet<NSNumber *> *ids = [NSMutableSet set];
    if (!leftOut.count || !managedDisplaySpaces || !spacesForWindows) return ids;
    NSMutableSet<NSString *> *names = [NSMutableSet set];
    for (NSNumber *display in leftOut) {
        NSString *name = displayName(display.unsignedIntValue);
        if (name) [names addObject:name];
    }
    int connection = mainConnectionID();
    NSMutableSet<NSNumber *> *otherSpaces = [NSMutableSet set];
    for (NSDictionary *managed in CFBridgingRelease(managedDisplaySpaces(connection))) {
        if (![names containsObject:managed[@"Display Identifier"]]) continue;
        for (NSDictionary *space in managed[@"Spaces"]) if (space[@"id64"]) [otherSpaces addObject:space[@"id64"]];
    }
    for (NSNumber *wid in windows) {
        NSArray *spaces = CFBridgingRelease(spacesForWindows(connection, 7, (__bridge CFArrayRef)@[wid]));
        for (NSNumber *space in spaces) if ([otherSpaces containsObject:space]) { [ids addObject:wid]; break; }
    }
    return ids;
}

/// Every window on the screens (the wallpaper and the desktop too) whose centre lies on a display left out, front to back.
static NSArray<NSNumber *> *allWindowsAt(NSArray<NSNumber *> *leftOut) {
    NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
    for (NSDictionary *window in list) {
        CGRect frame;
        if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds], &frame)) continue;
        CGDirectDisplayID under = displayAt(CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)));
        if (under && [leftOut containsObject:@(under)]) [ids addObject:window[(id)kCGWindowNumber]];
    }
    return ids;
}

static void releaseCovers(void) {
    for (NSNumber *cover in wallpaperCovers) releaseWindow(mainConnectionID(), cover.unsignedIntValue);
    [wallpaperCovers removeAllObjects];
    coversKey = nil;
    coversShown = NO;
}

/// Makes a picture of each other display's wallpaper, at its place and level, for a zone on `display` (ordered out until a zone is held): Mission
/// Control, made for one display only, takes the other displays' wallpapers away while it is open. Those made last stay when they show the same (the
/// same wallpaper windows at the same places, on the same desktops), and while they are in. The pictures are windows of the window server's own
/// (AppKit's views cannot take layers in the Dock); making them takes tens of milliseconds, so they are made when the app readies the zone.
// shortcut: the pictures stay made between zones (a display's pixels each); release them after each zone if the Dock's memory matters.
static void prepareCovers(CGDirectDisplayID display) {
    if (!captureWindows || !newWindow || !newRegion || !windowContext || !setWindowLevel || !setWindowTags || !releaseWindow) return;
    if (coversShown && display == coversDisplay) return;
    NSMutableArray<NSDictionary *> *wallpapers = [NSMutableArray array];
    NSMutableString *key = [NSMutableString stringWithFormat:@"%u", display];
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
    for (NSDictionary *window in list) {
        CGRect frame = CGRectZero;
        if (![window[(id)kCGWindowOwnerName] isEqual:@"WindowManager"] || ![window[(id)kCGWindowName] isEqual:@"Wallpaper"] ||
            !CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds], &frame)) continue;
        CGDirectDisplayID under = displayAt(CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)));
        if (!under || under == display) continue;
        [wallpapers addObject:window];
        [key appendFormat:@" %@ %@ %llu", window[(id)kCGWindowNumber], NSStringFromRect(NSRectFromCGRect(frame)), spaceOn(under)];
    }
    if ([key isEqualToString:coversKey]) return;
    uint64_t began = now();
    releaseCovers();
    coversKey = key;
    coversDisplay = display;
    int connection = mainConnectionID();
    for (NSDictionary *window in wallpapers) {
        CGRect frame = CGRectZero;
        CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds], &frame);
        uint32_t wallpaper = [window[(id)kCGWindowNumber] unsignedIntValue], cover = 0;
        NSArray *images = CFBridgingRelease(captureWindows(connection, &wallpaper, 1, (1 << 11) | (1 << 8)));
        CGRect shape = CGRectMake(0, 0, frame.size.width, frame.size.height);
        CFTypeRef region = NULL;
        if (images.count == 0 || newRegion(&shape, &region) != kCGErrorSuccess) continue;
        CGError made = newWindow(connection, 2, (float)frame.origin.x, (float)frame.origin.y, region, &cover);
        CFRelease(region);
        if (made != kCGErrorSuccess) continue;
        uint64_t sticky = 1ULL << 11;   // on every desktop
        setWindowTags(connection, cover, &sticky, 64);
        setWindowLevel(connection, cover, [window[(id)kCGWindowLayer] intValue]);
        CGContextRef context = windowContext(connection, cover, NULL);
        if (context) {
            CGContextDrawImage(context, shape, (__bridge CGImageRef)images[0]);
            CGContextFlush(context);
            CGContextRelease(context);
        }
        [wallpaperCovers addObject:@(cover)];
    }
    os_log_info(payloadLog(), "%lu wallpaper pictures made in %llu ms", (unsigned long)wallpaperCovers.count, (now() - began) / millisecond);
}

/// Puts the pictures of the other displays' wallpapers in for a zone on `display` (made now if those made ahead show something else); gives them.
static NSArray<NSNumber *> *showCovers(CGDirectDisplayID display) {
    prepareCovers(display);
    int connection = mainConnectionID();
    for (NSNumber *cover in wallpaperCovers) orderWindow(connection, cover.unsignedIntValue, 1, 0);
    coversShown = wallpaperCovers.count > 0;
    return [wallpaperCovers copy];
}

/// Takes the pictures out once WindowManager has made its wallpapers again, unless a zone is held by then.
static void hideCoversLater(void) {
    if (!coversShown) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), queue, ^{
        if (heldZone || !coversShown) return;
        for (NSNumber *cover in wallpaperCovers) orderWindow(mainConnectionID(), cover.unsignedIntValue, 0, 0);
        coversShown = NO;
    });
}

/// Makes the row of desktops at the top of Mission Control clear (its windows are made anew at every opening); the reveal hook keeps it from growing.
static void hideDesktopsRow(void) {
    if (!setWindowAlpha) return;
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
    int connection = mainConnectionID();
    for (NSDictionary *window in list) {
        if ([window[(id)kCGWindowOwnerName] isEqual:@"WindowManager"] && [window[(id)kCGWindowName] isEqual:@"Spaces Bar"] &&
            [window[(id)kCGWindowAlpha] doubleValue] > 0) {
            setWindowAlpha(connection, [window[(id)kCGWindowNumber] unsignedIntValue], 0);
        }
    }
}

/// Orders each of `windows` again where it stands (`order` is front to back), which changes nothing on the screens but tells WindowManager of it:
/// with skip on it hears a window listed as out as ordered out and leaves it out of its model, else it takes it back. Waits until WindowManager has
/// heard the last of them, the frontmost, the marker (it hears them in turn), `hearTime` at most. Gives how long that took (microseconds; 0 with none).
static uint64_t reorderAndWait(NSArray<NSNumber *> *order, NSSet<NSNumber *> *windows) {
    volatile KeptWindows *page = keptPage;
    NSUInteger front = [order indexOfObjectPassingTest:^BOOL(NSNumber *wid, NSUInteger i, BOOL *stop) { return [windows containsObject:wid]; }];
    if (!page || front == NSNotFound) return 0;
    uint64_t began = now();
    page->heard = 0;
    page->marker = order[front].unsignedIntValue;
    __atomic_thread_fence(__ATOMIC_SEQ_CST);
    int connection = mainConnectionID();
    for (NSInteger i = (NSInteger)order.count - 1; i >= 0; i--) {   // back to front
        if (![windows containsObject:order[i]]) continue;
        uint32_t wid = order[i].unsignedIntValue;
        if (i + 1 < (NSInteger)order.count) orderWindow(connection, wid, 1, order[i + 1].unsignedIntValue);   // above the one behind it
        else orderWindow(connection, wid, i > 0 ? -1 : 1, i > 0 ? order[i - 1].unsignedIntValue : 0);   // the last: below the one in front
    }
    for (useconds_t waited = 0; page->heard != page->marker && waited < hearTime; waited += 200) usleep(200);
    if (page->heard != page->marker) os_log_error(payloadLog(), "WindowManager did not hear the orders within %u ms", hearTime / 1000);
    return (now() - began) / (millisecond / 1000);
}

/// Gives windows kept out back to WindowManager: each one still on the screens is ordered again where it stands with skip off, and the screens' list
/// keeps them until WindowManager has heard them. The file that lists them goes then: a Dock that ends on the way, or one that has not reached the
/// pages yet (the loader shares them after it starts), finds it later.
static void giveBack(NSSet<NSNumber *> *out) {
    volatile KeptWindows *page = keptPage;
    if (!page || !orderWindow) return;
    page->skip = 0;
    NSArray<NSNumber *> *order = windowsInOrder(nil);
    NSMutableSet<NSNumber *> *back = [NSMutableSet setWithArray:order];
    [back intersectSet:out ?: [NSSet set]];
    uint64_t heard = reorderAndWait(order, back);
    // "keep" stays on a second longer: WindowManager lists the other displays' windows by itself only about 0.2 s after Mission Control has gone, and
    // a list without them in between would take them off the screens (a blink). A zone held again meanwhile keeps it.
    // shortcut: a time, not WindowManager's own list; tie it to that list if a window closed or minimized in that second shows up.
    // The file goes with it: a Dock that ends meanwhile leaves it for the next one to give back.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), queue, ^{
        if (heldZone || !keptPage) return;
        keptPage->keep = 0;
        [NSFileManager.defaultManager removeItemAtPath:keptFile() error:nil];
    });
    os_log_info(payloadLog(), "%lu windows given back, heard in %llu us", (unsigned long)back.count, heard);
}

static void lookAtZone(void);

/// The windows dimmed for the search of a layout's Mission Control: by window, the alpha it had, then where its fade started, goes and began.
static NSMutableDictionary<NSNumber *, NSArray<NSNumber *> *> *dimmed;
static dispatch_source_t dimFade;

static NSString *dimmedFile(void) {
    return [keptFile().stringByDeletingLastPathComponent stringByAppendingPathComponent:@"zone-dimmed"];
}

static void stepDim(void) {
    BOOL moving = NO;
    for (NSNumber *wid in dimmed.allKeys) {
        NSArray<NSNumber *> *d = dimmed[wid];
        double p = MIN(1.0, (now() - d[3].unsignedLongLongValue) / (150.0 * millisecond));
        setWindowAlpha(mainConnectionID(), wid.unsignedIntValue, d[1].floatValue + (d[2].floatValue - d[1].floatValue) * (float)(p * (2 - p)));
        if (p < 1) moving = YES;
        else if (d[2].floatValue == d[0].floatValue) [dimmed removeObjectForKey:wid];
    }
    if (moving) return;
    dispatch_source_cancel(dimFade);
    dimFade = nil;
    if (!dimmed.count) [NSFileManager.defaultManager removeItemAtPath:dimmedFile() error:nil];
}

/// These are dimmed to 0.3 of what they were, and no others.
static void dimWindows(NSSet<NSNumber *> *wanted) {
    if (!setWindowAlpha || !getWindowAlpha) return;
    if (!dimmed) dimmed = [NSMutableDictionary dictionary];
    NSMutableSet<NSNumber *> *all = [NSMutableSet setWithArray:dimmed.allKeys];
    [all unionSet:wanted];
    if (!all.count) return;
    for (NSNumber *wid in all) {
        float current = 1;
        if (getWindowAlpha(mainConnectionID(), wid.unsignedIntValue, &current) != kCGErrorSuccess) { [dimmed removeObjectForKey:wid]; continue; }
        NSNumber *before = dimmed[wid].firstObject ?: @(current);
        float goal = [wanted containsObject:wid] ? before.floatValue * 0.3f : before.floatValue;
        dimmed[wid] = @[before, @(current), @(goal), @(now())];
    }
    // For a Dock that ends on the way: window and the alpha it had.
    NSMutableString *record = [NSMutableString string];
    for (NSNumber *wid in dimmed) [record appendFormat:@"%@ %@\n", wid, dimmed[wid].firstObject];
    [record writeToFile:dimmedFile() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    if (dimFade) return;
    dimFade = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    dispatch_source_set_timer(dimFade, DISPATCH_TIME_NOW, NSEC_PER_SEC / 60, 0);
    dispatch_source_set_event_handler(dimFade, ^{ stepDim(); });
    dispatch_resume(dimFade);
}

static void dimAsked(void) {
    NSString *path = [keptFile().stringByDeletingLastPathComponent stringByAppendingPathComponent:@"dim"];
    NSString *content = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    NSMutableSet<NSNumber *> *wanted = [NSMutableSet set];
    for (NSString *word in [content componentsSeparatedByString:@" "]) if (heldZone && word.longLongValue) [wanted addObject:@(word.longLongValue)];
    dimWindows(wanted);
}

/// The displays the Mission Control held is not made on: every display but the zone's; for a layout (`zoneDisplay` 0) those showing a full screen
/// app, whose windows would be kept out of the model, which empties and leaves its desktop.
static NSArray<NSNumber *> *displaysLeftOut(BOOL layout, CGDirectDisplayID zoneDisplay) {
    NSMutableArray<NSNumber *> *leftOut = [NSMutableArray array];
    CGDirectDisplayID displays[leftOutLimit];
    uint32_t count = 0;
    if ((!layout && !zoneDisplay) || CGGetActiveDisplayList(leftOutLimit, displays, &count) != kCGErrorSuccess) return leftOut;
    NSMutableSet<NSString *> *fullScreen = [NSMutableSet set];
    if (layout && managedDisplaySpaces) {
        for (NSDictionary *managed in CFBridgingRelease(managedDisplaySpaces(mainConnectionID()))) {
            if ([managed[@"Current Space"][@"type"] intValue] == 4 && managed[@"Display Identifier"]) [fullScreen addObject:managed[@"Display Identifier"]];
        }
    }
    for (uint32_t i = 0; i < count; i++) {
        BOOL out = layout ? [fullScreen containsObject:displayName(displays[i]) ?: @""] : displays[i] != zoneDisplay;
        if (out) [leftOut addObject:@(displays[i])];
    }
    return leftOut;
}

/// The zones of a layout's request (its first line: "layout", then x y width height for each), or none for a single zone's.
static NSArray<NSString *> *layoutZones(NSString *content) {
    NSArray<NSString *> *words = [[content componentsSeparatedByString:@"\n"].firstObject componentsSeparatedByString:@" "];
    if (![words.firstObject isEqual:@"layout"] || words.count < 5 || (words.count - 1) % 4 != 0 || (words.count - 1) / 4 > zoneCapacity) return @[];
    return [words subarrayWithRange:NSMakeRange(1, words.count - 1)];
}

/// The marks held now, each with its display (`markStep`), and the one of each two that is out of Mission Control.
static NSDictionary<NSNumber *, NSNumber *> *displayOfMark;
static NSMutableSet<NSNumber *> *restingMarks;

/// The marks of the displays a layout's request scrolls (their zones, past `markFrom`, move with the scroll), or all of them when it scrolls none.
static NSSet<NSNumber *> *scrolledMarks(NSArray<NSString *> *layout, NSDictionary<NSNumber *, NSNumber *> *zoneOfWindow) {
    static NSDictionary<NSNumber *, NSNumber *> *places;   // each display's scroll in the request before
    NSMutableDictionary<NSNumber *, NSNumber *> *displays = [NSMutableDictionary dictionary], *now = [NSMutableDictionary dictionary];
    NSMutableSet<NSNumber *> *scrolled = [NSMutableSet set];
    for (NSNumber *wid in zoneOfWindow) {
        NSUInteger at = zoneOfWindow[wid].unsignedIntegerValue * 4;
        if (at + 3 >= layout.count || layout[at].doubleValue < markFrom) continue;
        NSNumber *display = @((NSUInteger)(layout[at + 1].doubleValue / markStep));
        displays[wid] = display;
        now[display] = @(layout[at].doubleValue);
        if (![places[display] isEqual:now[display]]) [scrolled addObject:wid];
    }
    places = now;
    displayOfMark = displays;
    return scrolled.count ? scrolled : [NSSet setWithArray:displays.allKeys];
}

/// The marks that are to be out: of `turned` the ones that were in (of two new ones the later), of the others those that are out.
static NSSet<NSNumber *> *marksToRest(NSSet<NSNumber *> *turned) {
    NSMutableDictionary<NSNumber *, NSNumber *> *rest = [NSMutableDictionary dictionary];
    for (NSNumber *wid in [displayOfMark.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (!rest[displayOfMark[wid]] || [restingMarks containsObject:wid] != [turned containsObject:wid]) rest[displayOfMark[wid]] = wid;
    }
    return [NSSet setWithArray:rest.allValues];
}

/// Looks whether WindowManager laid every display of the layout out where its marks are now, and asks again for one it did not (two asks between two of
/// its frames leave the marks as they were). An ask gets `layoutTime` first.
static void askForMissedLayouts(void) {
    volatile ZoneArea *area = areaPage;
    volatile KeptWindows *page = keptPage;
    volatile TaggedWindows *tagged = (volatile TaggedWindows *)((volatile char *)area + taggedAt);
    if (!page || !area->zoneCount || layoutAsks >= 5 || now() - layoutAskedAt < layoutTime) return;
    NSMutableSet<NSNumber *> *missed = [NSMutableSet set];
    for (uint32_t i = 0; i < tagged->count; i++) {
        NSNumber *wid = @(tagged->windows[i].window), *display = displayOfMark[wid];
        uint32_t zone = tagged->windows[i].tag - 1;
        if (!display || zone >= area->zoneCount || display.unsignedIntegerValue >= markCapacity) continue;
        if (tagged->laidAt[display.unsignedIntegerValue] != (int32_t)(area->zones[zone][0] * 16)) [missed addObject:wid];
    }
    if (!missed.count) return;
    layoutAskedAt = now();
    layoutAsks++;
    restingMarks = [marksToRest(missed) mutableCopy];
    NSMutableSet<NSNumber *> *out = [heldOut mutableCopy];
    [out minusSet:missed];
    [out unionSet:restingMarks];
    heldOut = out;
    for (uint32_t i = 0; i < page->count; i++) {
        NSNumber *wid = @(page->windows[i].window);
        if ([missed containsObject:wid]) page->windows[i].kept = [restingMarks containsObject:wid] ? keptOut : 0;
    }
    reorderAndWait(windowsInOrder(missed), missed);
    os_log_info(payloadLog(), "asked again for the layout of %lu displays", (unsigned long)missed.count / 2);
}

/// What a zone held brings along, however it is held.
static void beginHold(NSString *content, BOOL awake) {
    heldZone = content;
    zoneSeen = NO;
    zoneAwake = awake;
    zoneAskedAt = layoutAskedAt = now();
    layoutAsks = 0;
    if (awake) dispatch_async(dispatch_get_main_queue(), ^{ dockNotification(CFSTR("com.apple.expose.awake"), NULL); });
    if (!zoneWatch) {
        zoneWatch = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
        dispatch_source_set_timer(zoneWatch, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 30), NSEC_PER_SEC / 30, NSEC_PER_SEC / 300);
        dispatch_source_set_event_handler(zoneWatch, ^{ lookAtZone(); });
        dispatch_resume(zoneWatch);
    }
    setHeld(YES);
}

/// The zone of each window of a request: a layout's from its fourth line, in the order of the second; all of them in the only one of a single zone's.
static NSDictionary<NSNumber *, NSNumber *> *zonesOfWindows(NSArray<NSString *> *lines, BOOL layout) {
    NSArray<NSString *> *windows = [lines[1] componentsSeparatedByString:@" "], *zones = layout && lines.count > 3 ? [lines[3] componentsSeparatedByString:@" "] : @[];
    NSMutableDictionary<NSNumber *, NSNumber *> *zoneOfWindow = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < windows.count; i++) {
        if (windows[i].longLongValue && (!layout || i < zones.count)) zoneOfWindow[@(windows[i].longLongValue)] = layout ? @(zones[i].intValue) : @0;
    }
    return zoneOfWindow;
}

/// A layout's fifth line: where windows that moved stand now (window, x, y, width, height each).
static NSDictionary<NSNumber *, NSDictionary *> *movedWindows(NSArray<NSString *> *lines) {
    NSMutableDictionary<NSNumber *, NSDictionary *> *frames = [NSMutableDictionary dictionary];
    NSArray<NSString *> *moved = lines.count > 4 ? [lines[4] componentsSeparatedByString:@" "] : @[];
    for (NSUInteger i = 0; i + 4 < moved.count; i += 5)
        frames[@(moved[i].longLongValue)] = CFBridgingRelease(CGRectCreateDictionaryRepresentation(
            CGRectMake(moved[i + 1].doubleValue, moved[i + 2].doubleValue, moved[i + 3].doubleValue, moved[i + 4].doubleValue)));
    return frames;
}

/// `holdZone` where the Dock draws Mission Control: its own layout code is run in the zones, and nothing is ordered or listed.
static BOOL holdZoneInDock(NSString *content, BOOL awake) {
    NSArray<NSString *> *lines = [content componentsSeparatedByString:@"\n"], *layout = layoutZones(content), *frame = layout.count ? layout : zoneFrame(content);
    if (!owner || frame.count < 4 || lines.count < 2) return NO;
    DockExposeZones *zones = [DockExposeZones new];
    NSMutableArray<NSValue *> *frames = [NSMutableArray array];
    for (NSUInteger i = 0; i + 3 < frame.count; i += 4)
        [frames addObject:@(CGRectMake(frame[i].doubleValue, frame[i + 1].doubleValue, frame[i + 2].doubleValue, frame[i + 3].doubleValue))];
    zones.frames = frames;
    zones.zoneOfWindow = zonesOfWindows(lines, layout.count > 0);
    if (layout.count) zones.moved = movedWindows(lines);
    zones.displaysLeftOut = [NSSet setWithArray:displaysLeftOut(layout.count > 0, layout.count ? 0 : displayAt(zoneCentre(frame)))];
    NSArray<NSString *> *accent = lines.count > 2 ? [lines[2] componentsSeparatedByString:@" "] : @[];
    if (accent.count == 4) zones.color = CFBridgingRelease(CGColorCreateSRGB(accent[0].doubleValue, accent[1].doubleValue, accent[2].doubleValue, accent[3].doubleValue));
    DockExposeHold(zones);
    beginHold(content, awake);
    os_log_info(payloadLog(), "%lu zones held in the Dock, %lu windows", (unsigned long)frames.count, (unsigned long)zones.zoneOfWindow.count);
    return YES;
}

/// Holds the zone `content` describes (the lines the app wrote: its frame, the windows it shows, the app's colour): every other window of its display
/// is kept out of Mission Control where it stands, those of the other displays are left as they are (only put back into the screens' list), and the
/// area is turned on once WindowManager has heard it all; `awake` opens Mission Control. A zone held already makes way for it in the same step, the
/// area on: only the windows that change sides are ordered again. Gives whether the zone is held. A layout's request holds every zone of it at once,
/// on every display but those showing a full screen app.
static BOOL holdZone(NSString *content, BOOL awake) {
    if (dockDraws) return holdZoneInDock(content, awake);
    volatile ZoneArea *area = areaPage;
    volatile KeptWindows *page = keptPage;
    NSArray<NSString *> *lines = [content componentsSeparatedByString:@"\n"];
    NSArray<NSString *> *layout = layoutZones(content);
    NSArray<NSString *> *frame = layout.count ? @[] : zoneFrame(content);
    if (!area || !page || !orderWindow || !owner || (frame.count != 4 && !layout.count) || lines.count < 2) return NO;
    uint64_t began = now();
    NSMutableSet<NSNumber *> *shown = [NSMutableSet set];
    for (NSString *word in [lines[1] componentsSeparatedByString:@" "]) if (word.longLongValue) [shown addObject:@(word.longLongValue)];
    NSArray<NSNumber *> *all = windowsInOrder(shown);
    NSArray<NSNumber *> *order = [all subarrayWithRange:NSMakeRange(0, MIN(all.count, (NSUInteger)keptCapacity))];
    // The windows of the other displays are left alone: one taken out of WindowManager's model would empty its desktop (a full screen app's is
    // then hidden and left), and Mission Control is not made there anyway.
    CGDirectDisplayID zoneDisplay = layout.count ? 0 : displayAt(zoneCentre(frame));
    NSArray<NSNumber *> *leftOut = displaysLeftOut(layout.count > 0, zoneDisplay);
    NSSet<NSNumber *> *elsewhere = windowsOnDisplays(leftOut, order);
    NSMutableSet<NSNumber *> *out = [NSMutableSet setWithArray:order];
    [out minusSet:shown];
    [out minusSet:elsewhere];
    NSDictionary<NSNumber *, NSNumber *> *zoneOfWindow = layout.count ? zonesOfWindows(lines, YES) : @{};
    // One of the two marks of a display is always out. WindowManager lays a display out again when the windows it shows there change, so the two change
    // places on each display that scrolled, or on all when none did. (Out and back again may both be heard between two of its frames: no change to it.)
    if (!heldZone) restingMarks = nil;
    NSSet<NSNumber *> *scrolled = scrolledMarks(layout, zoneOfWindow);
    restingMarks = [marksToRest(scrolled) mutableCopy];
    [out unionSet:restingMarks];
    NSString *record = [[out.allObjects componentsJoinedByString:@" "] stringByAppendingString:@"\n"];
    if (![record writeToFile:keptFile() atomically:YES encoding:NSUTF8StringEncoding error:nil]) return NO;
    // The other displays' windows are only put back into the screens' list (WindowManager leaves them out of it), never ordered; their
    // wallpaper and desktop, which are not in the order, go at the back.
    if (!zoneDisplay && coversShown) {   // a zone held before this one put them in
        for (NSNumber *cover in wallpaperCovers) orderWindow(mainConnectionID(), cover.unsignedIntValue, 0, 0);
        coversShown = NO;
    }
    NSArray<NSNumber *> *otherDisplays = !zoneDisplay ? allWindowsAt(leftOut) : [showCovers(zoneDisplay) arrayByAddingObjectsFromArray:allWindowsAt(leftOut)];
    NSMutableArray<NSNumber *> *listed = [order mutableCopy];
    for (NSNumber *wid in otherDisplays) if (![listed containsObject:wid] && listed.count < keptCapacity) [listed addObject:wid];
    NSMutableSet<NSNumber *> *untouched = [NSMutableSet setWithArray:otherDisplays];
    [untouched unionSet:elsewhere];
    if (layout.count) {   // an empty frame far from every display: the frame function gives each display its own
        area->x = area->y = -1e9; area->width = area->height = 0;
        for (NSUInteger i = 0; i < layout.count; i++) area->zones[i / 4][i % 4] = layout[i].doubleValue;
    } else {
        area->x = frame[0].doubleValue; area->y = frame[1].doubleValue; area->width = frame[2].doubleValue; area->height = frame[3].doubleValue;
    }
    if (!standing || !missionControlShows()) standing = [NSMutableDictionary dictionary];
    if (layout.count) [standing addEntriesFromDictionary:movedWindows(lines)];
    uint32_t windows = 0, tags = 0;
    volatile TaggedWindows *tagged = (volatile TaggedWindows *)((volatile char *)area + taggedAt);
    // All windows, not those on screen only: one out of sight for a moment (two scrolls in quick turn) would lose its zone.
    NSArray *infos = !zoneOfWindow.count ? @[] : CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID));
    for (NSDictionary *info in infos) {
        NSNumber *wid = info[(id)kCGWindowNumber] ?: @0, *zone = zoneOfWindow[wid];
        if (zone && !standing[wid]) standing[wid] = info[(id)kCGWindowBounds];
        CGRect bounds;
        if (!zone || windows >= windowCapacity || !CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)standing[wid], &bounds)) continue;
        area->windows[windows].x = bounds.origin.x;
        area->windows[windows].y = bounds.origin.y;
        area->windows[windows].w = bounds.size.width;
        area->windows[windows].h = bounds.size.height;
        area->windows[windows++].zone = zone.unsignedIntValue;
        // Every window, by its number: WindowManager may still have a moved window where it stood, which says nothing of its zone.
        if (tags >= taggedCapacity) continue;
        tagged->windows[tags].window = wid.unsignedIntValue;
        tagged->windows[tags++].tag = zone.unsignedIntValue + 1;
    }
    area->windowCount = windows;
    tagged->count = tags;
    area->matched = 0;
    area->zoneCount = (uint32_t)(layout.count / 4);
    // The windows that change sides: out now and not before, or the other way (one that left the screens needs nothing).
    NSMutableSet<NSNumber *> *changed = [out mutableCopy];
    if (heldOut) {
        [changed minusSet:heldOut];
        NSMutableSet<NSNumber *> *back = [heldOut mutableCopy];
        [back minusSet:out];
        [back intersectSet:[NSSet setWithArray:order]];
        [changed unionSet:back];
    } else {
        page->keep = 0;
        page->skip = 0;
    }
    // A zone held already has its list written over in place, the count last: nothing it keeps is let go meanwhile.
    for (NSUInteger i = 0; i < listed.count; i++) {
        page->windows[i].window = listed[i].unsignedIntValue;
        page->windows[i].kept = [out containsObject:listed[i]] ? keptOut : [untouched containsObject:listed[i]] ? keptInSight : 0;
    }
    page->count = (uint32_t)listed.count;
    page->skip = 1;
    page->keep = 1;
    uint64_t heard = reorderAndWait(order, changed);
    // The windows that changed zones leave and come back: WindowManager keeps what it made for them by their zone.
    if (heldZone && layout.count) {
        NSArray<NSString *> *before = [heldZone componentsSeparatedByString:@"\n"];
        NSMutableDictionary<NSString *, NSString *> *zoneBefore = [NSMutableDictionary dictionary];
        NSArray<NSString *> *ids = before.count > 3 ? [before[1] componentsSeparatedByString:@" "] : @[], *of = before.count > 3 ? [before[3] componentsSeparatedByString:@" "] : @[];
        for (NSUInteger i = 0; i < ids.count && i < of.count; i++) zoneBefore[ids[i]] = of[i];
        NSMutableIndexSet *again = [NSMutableIndexSet indexSet];
        NSMutableSet<NSNumber *> *back = [NSMutableSet set];
        for (NSUInteger i = 0; i < listed.count; i++) {
            NSNumber *zone = zoneOfWindow[listed[i]];
            if (!zone || [out containsObject:listed[i]] || [zoneBefore[listed[i].stringValue] isEqual:zone.stringValue]) continue;
            [again addIndex:i];
            [back addObject:listed[i]];
        }
        [again enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) { page->windows[i].kept = keptOut; }];
        reorderAndWait(order, back);
        [again enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) { page->windows[i].kept = 0; }];
        reorderAndWait(order, back);
    }
    uint32_t count = 0;
    for (NSNumber *wid in untouched) if (count < untouchedCapacity) area->untouched[count++] = wid.unsignedIntValue;
    area->untouchedCount = count;
    NSArray<NSString *> *accent = lines.count > 2 ? [lines[2] componentsSeparatedByString:@" "] : @[];
    if (accent.count == 4) {
        double red = accent[0].doubleValue, green = accent[1].doubleValue, blue = accent[2].doubleValue, alpha = accent[3].doubleValue;
        // shortcut: the colour made before is left (a few bytes) when the app's colour changes; release it if that happens often.
        if (red != area->red || green != area->green || blue != area->blue || alpha != area->alpha) area->color = 0;
        area->red = red; area->green = green; area->blue = blue; area->alpha = alpha;
    }
    for (NSUInteger i = 0; i < leftOut.count; i++) area->leftOut[i] = leftOut[i].unsignedIntValue;
    area->leftOutCount = (uint32_t)leftOut.count;
    NSUInteger spaces = 0;
    for (NSNumber *display in leftOut) {
        uint64_t space = spaceOn(display.unsignedIntValue);
        if (space) area->leftOutSpaces[spaces++] = space;
    }
    area->leftOutSpaces[spaces] = 0;
    __atomic_thread_fence(__ATOMIC_SEQ_CST);
    area->on = 1;
    BOOL replaced = heldZone != nil;
    heldOut = out;
    beginHold(content, awake);
    os_log_info(payloadLog(), "zone held%s in %llu us: %lu windows out, %lu ordered again, heard in %llu us", replaced ? " in place of another" : "",
                (now() - began) / (millisecond / 1000), (unsigned long)out.count, (unsigned long)changed.count, heard);
    return YES;
}

/// Gives the windows of the zone held back to WindowManager and turns the area off, unless the gate let a call through meanwhile (its gesture's end
/// needs the area: the next look tries again). `why` goes to the log.
static void releaseZone(const char *why) {
    volatile ZoneArea *area = areaPage;
    if (area) {
        area->on = 0;
        __atomic_thread_fence(__ATOMIC_SEQ_CST);   // the gate writes its time, then reads "on": one of the two sees the other
        if (gestureMayGoOn(area)) { area->on = 1; return; }
    }
    if (zoneWatch) { dispatch_source_cancel(zoneWatch); zoneWatch = nil; }
    uint64_t sinceCall = area ? (now() - area->gestureAt) / millisecond : 0, sinceLift = (now() - liftedAt) / millisecond;
    dimWindows([NSSet set]);
    if (dockDraws) DockExposeHold(nil);
    giveBack(heldOut);
    heldZone = nil;
    heldOut = nil;
    hideCoversLater();
    setHeld(NO);
    os_log_info(payloadLog(), "zone let go (%{public}s), %llu ms after the gate's last call, %llu ms after the lift", why, sinceCall, sinceLift);
}

/// Looked at thirty times a second while a zone is held: the row of desktops is made clear as soon as its Mission Control shows; once that has gone
/// (or did not come), with no gesture that may still get calls, the zone is let go.
static void lookAtZone(void) {
    volatile ZoneArea *area = areaPage;
    if (!heldZone || (!area && !dockDraws)) { releaseZone("no zone"); return; }
    BOOL shows = missionControlShows();
    if (!dockDraws) hideDesktopsRow();   // also before the shield shows: the row is there already while the fingers still move it
    if (shows) {
        if (!zoneSeen) os_log_info(payloadLog(), "the zone's Mission Control shows, %llu ms after the zone was held", (now() - zoneAskedAt) / millisecond);
        if (!zoneSeen && area && area->zoneCount) os_log_info(payloadLog(), "layout: %u zones, %u windows listed, %u told by their frames", area->zoneCount, area->windowCount, area->matched);
        zoneSeen = YES;
        zoneAwake = NO;
        if (area) askForMissedLayouts();
        return;
    }
    if (area ? gestureMayGoOn(area) : fingersDown()) return;
    // Asked for, or begun by the fingers (and still the zone the app readies): it is on its way for a moment, seen once it stands still.
    uint64_t since = MAX(zoneAskedAt, MAX(area ? area->gestureAt : 0, liftedAt));
    if (!zoneSeen && now() - since < showTime && (zoneAwake || [heldZone isEqualToString:preparedZone])) return;
    releaseZone(zoneSeen ? "closed" : "did not show");
}

/// What an earlier Dock kept out and did not give back (its file lists it); a Mission Control it left open goes first: it would lay the windows out
/// as they come back.
static void giveBackLeftovers(void) {
    if (areaPage) areaPage->on = 0;
    if (!dimmed.count && setWindowAlpha) {
        NSString *left = [NSString stringWithContentsOfFile:dimmedFile() encoding:NSUTF8StringEncoding error:nil];
        for (NSString *line in [left componentsSeparatedByString:@"\n"]) {
            NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
            if (words.count == 2) setWindowAlpha(mainConnectionID(), (uint32_t)words[0].longLongValue, words[1].floatValue);
        }
        if (left) [NSFileManager.defaultManager removeItemAtPath:dimmedFile() error:nil];
    }
    NSString *record = [NSString stringWithContentsOfFile:keptFile() encoding:NSUTF8StringEncoding error:nil];
    if (!record || !keptPage) return;
    if (missionControlShows() && dockNotification) dispatch_sync(dispatch_get_main_queue(), ^{ dockNotification(CFSTR("com.apple.expose.awake"), NULL); });
    NSMutableSet<NSNumber *> *out = [NSMutableSet set];
    for (NSString *word in [record componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        if (word.longLongValue) [out addObject:@(word.longLongValue)];
    }
    giveBack(out);
}

/// The app asks the zone's Mission Control to close (the shortcut, two fingers down): the notification that opens it closes it too.
static void closeZone(void) {
    if (!heldZone || !dockNotification || !missionControlShows()) return;
    dispatch_async(dispatch_get_main_queue(), ^{ dockNotification(CFSTR("com.apple.expose.awake"), NULL); });
}

/// The app readied a zone for the gesture (the prepared file, empty for none): the pictures it needs are made now, so holding it takes no time. A zone
/// still held with no Mission Control on screen (the area stays on while a gesture may end) makes way for it at once, unless its own was asked for and
/// is on its way: the gate lets the next gesture through for the zone held, so that must be the one readied now.
static void prepareZone(void) {
    NSString *content = [NSString stringWithContentsOfFile:preparedFile() encoding:NSUTF8StringEncoding error:nil];
    preparedZone = content.length ? content : nil;
    NSArray<NSString *> *frame = zoneFrame(preparedZone);
    BOOL layout = layoutZones(preparedZone).count > 0;   // a layout's: every display, no covers
    if ((frame.count != 4 && !layout) || !owner || missionControlShows()) return;   // (a Mission Control takes the wallpapers away)
    if (!heldZone) { if (!layout && !dockDraws) prepareCovers(displayAt(zoneCentre(frame))); }
    else if (!zoneAwake && ![heldZone isEqualToString:preparedZone]) holdZone(preparedZone, NO);
}

/// A gesture begins and no zone is held: the zone the app readied is, if the pointer is on it (a layout's needs no pointer) and no Mission Control is
/// open (F3 or a hot corner opened the system's own: the gesture stays dropped).
static void holdForGesture(void) {
    NSArray<NSString *> *frame = zoneFrame(preparedZone);
    CGEventRef event = CGEventCreate(NULL);
    CGPoint pointer = event ? CGEventGetLocation(event) : CGPointZero;
    if (event) CFRelease(event);
    BOOL pointed = layoutZones(preparedZone).count || (frame.count == 4 && CGRectContainsPoint(CGRectMake(frame[0].doubleValue, frame[1].doubleValue, frame[2].doubleValue, frame[3].doubleValue), pointer));
    const char *why = !owner ? "no app" : !pointed ? "the pointer is on no zone readied" : missionControlShows() ? "a Mission Control is open" : NULL;
    if (why) { os_log_info(payloadLog(), "no zone for the gesture: %{public}s", why); return; }
    holdZone(preparedZone, NO);
}

/// The gate heard a gesture begin with the area off (it drops the calls until the area is on).
static void gestureBegan(void) {
    volatile ZoneArea *area = areaPage;
    if (!area || heldZone) return;
    os_log_info(payloadLog(), "gesture heard %llu us after the gate's call", (now() - area->gestureAt) / (millisecond / 1000));
    holdForGesture();
}

/// The same where the Dock draws Mission Control, asked as its gesture begins: while the system's gesture is the zones' only, it goes on with a zone held or not at all.
static BOOL gestureMayStart(void) {
    uint64_t state = 0;
    if (!owner || notify_get_state(zoneOnlyToken, &state) != NOTIFY_STATUS_OK || !state) return YES;
    if (!heldZone) holdForGesture();
    return heldZone != nil;
}

/// The app asked for the zone's Mission Control (the zone file): the zone is held and Mission Control opened; the zone held already is only opened,
/// unless that is on its way. The app hears the answer either way (`setHeld`).
static void exposeZone(void) {
    NSString *content = [NSString stringWithContentsOfFile:zoneFile() encoding:NSUTF8StringEncoding error:nil];
    if (missionControlShows()) {   // the system's own or the zone's open already; the layout's open one takes the zones of its next screen
        if (heldZone && layoutZones(content).count && layoutZones(heldZone).count && ![content isEqualToString:heldZone]) holdZone(content, NO);
        else setHeld(heldZone != nil);
        return;
    }
    if (heldZone && [content isEqualToString:heldZone]) {
        if (!zoneAwake && dockNotification) {
            zoneAwake = YES;
            zoneSeen = NO;
            zoneAskedAt = now();
            dispatch_async(dispatch_get_main_queue(), ^{ dockNotification(CFSTR("com.apple.expose.awake"), NULL); });
        }
        return;
    }
    if (!holdZone(content, YES)) setHeld(heldZone != nil);
}

/// Seconds since the epoch when a process began (0 when it is not known).
static double startTimeOf(pid_t pid) {
    struct proc_bsdinfo info;
    if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof(info)) != sizeof(info)) return 0;
    return info.pbi_start_tvsec + info.pbi_start_tvusec / 1000000.0;
}

/// Seconds since this process started.
static double dockAge(void) {
    double start = startTimeOf(getpid());
    return start ? [NSDate date].timeIntervalSince1970 - start : 0;
}

__attribute__((constructor)) static void start(void) {
    @autoreleasepool {
        void *skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW);
        if (!skyLight) return;
        mainConnectionID = (MainConnectionIDFunction)dlsym(skyLight, "SLSMainConnectionID");
        setWindowWarp = (SetWindowWarpFunction)dlsym(skyLight, "SLSSetWindowWarp");
        moveWindow = (MoveWindowFunction)dlsym(skyLight, "SLSMoveWindow");
        disableUpdate = (UpdatesFunction)dlsym(skyLight, "SLSDisableUpdate");
        reenableUpdate = (UpdatesFunction)dlsym(skyLight, "SLSReenableUpdate");
        transactionCreate = (TransactionCreateFunction)dlsym(skyLight, "SLSTransactionCreate");
        transactionSetWindowWarp = (TransactionSetWindowWarpFunction)dlsym(skyLight, "SLSTransactionSetWindowWarp");
        transactionCommit = (TransactionCommitFunction)dlsym(skyLight, "SLSTransactionCommit");
        orderWindow = (OrderWindowFunction)dlsym(skyLight, "SLSOrderWindow");
        setWindowAlpha = (SetWindowAlphaFunction)dlsym(skyLight, "SLSSetWindowAlpha");
        getWindowAlpha = (GetWindowAlphaFunction)dlsym(skyLight, "SLSGetWindowAlpha");
        currentSpace = (CurrentSpaceFunction)dlsym(skyLight, "SLSManagedDisplayGetCurrentSpace");
        managedDisplaySpaces = (ManagedDisplaySpacesFunction)dlsym(skyLight, "SLSCopyManagedDisplaySpaces");
        spacesForWindows = (SpacesForWindowsFunction)dlsym(skyLight, "SLSCopySpacesForWindows");
        captureWindows = (CaptureWindowsFunction)dlsym(skyLight, "SLSHWCaptureWindowList");
        newRegion = (NewRegionFunction)dlsym(skyLight, "CGSNewRegionWithRect");
        newWindow = (NewWindowFunction)dlsym(skyLight, "SLSNewWindow");
        windowContext = (WindowContextFunction)dlsym(skyLight, "SLWindowContextCreate");
        setWindowLevel = (SetWindowLevelFunction)dlsym(skyLight, "SLSSetWindowLevel");
        setWindowTags = (SetWindowTagsFunction)dlsym(skyLight, "SLSSetWindowTags");
        releaseWindow = (ReleaseWindowFunction)dlsym(skyLight, "SLSReleaseWindow");
        dockNotification = (DockNotificationFunction)dlsym(RTLD_DEFAULT, "CoreDockSendNotification");
        if (!mainConnectionID || !setWindowWarp) return;
        queue = dispatch_queue_create("PaneFlip.dockPayload", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
        writeLoaded();
        dockDraws = DockExposeDraws();
        // Asked on the main queue, which the payload's own never waits for where the Dock draws.
        DockExposeGestureMayStart = ^BOOL { __block BOOL may; dispatch_sync(queue, ^{ may = gestureMayStart(); }); return may; };
        if (dockDraws) dispatch_async(dispatch_get_main_queue(), ^{ if (!DockExposeStart()) notify_post("dev.paneflip.dockPayload.failed"); });
        dispatch_async(queue, ^{
            warped = [NSMutableSet set];
            held = [NSMutableSet set];
            wallpaperCovers = [NSMutableArray array];
            readOwner();
            watchArrivals(skyLight);
            // The owner is looked at twice a second: when it ends, its warps go, and its zone (the pictures too, once they are out).
            timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
            dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0), tickNanoseconds, NSEC_PER_SEC / 10);
            dispatch_source_set_event_handler(timer, ^{
                BOOL alive = readOwner();
                watchOwnerEnd();
                readZoneOnly();
                if (alive) return;
                // The groups, buttons and second bars go with the Dock's restart (the watcher kills this Dock about a second after the app's end), so the Dock changes once;
                // a Dock still here after the wait (no watcher) gets them taken off here.
                static BOOL revertWaits;
                if (!revertWaits) {
                    revertWaits = YES;
                    dispatch_async(dispatch_get_main_queue(), ^{ DockZoneGroupsGoodbye(); });
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), queue, ^{
                        revertWaits = NO;
                        if (!owner) dispatch_async(dispatch_get_main_queue(), ^{ DockZoneGroupsRevert(); });
                    });
                }
                arrivals = nil;
                unbindAll();
                clearAllWarps();
                preparedZone = nil;
                if (heldZone) releaseZone("no app");
                else if (!coversShown && wallpaperCovers.count) releaseCovers();
            });
            dispatch_resume(timer);
            static int warpToken;
            notify_register_dispatch("dev.paneflip.dockPayload.warp", &warpToken, queue, ^(int token) { applyWarps(); });
            static int landToken;
            notify_register_dispatch("dev.paneflip.dockPayload.land", &landToken, queue, ^(int token) { landWarps(); });
            static int zoneToken;
            notify_register_dispatch("dev.paneflip.dockPayload.zone", &zoneToken, queue, ^(int token) { exposeZone(); });
            static int closeToken, prepareToken, dimToken;
            notify_register_dispatch("dev.paneflip.dockPayload.dim", &dimToken, queue, ^(int token) { dimAsked(); });
            notify_register_dispatch("dev.paneflip.dockPayload.zoneClose", &closeToken, queue, ^(int token) { closeZone(); });
            notify_register_dispatch("dev.paneflip.dockPayload.zonePrepare", &prepareToken, queue, ^(int token) { prepareZone(); });
            static int gestureToken;
            notify_register_dispatch("dev.paneflip.dockPayload.gesture", &gestureToken, queue, ^(int token) { gestureBegan(); });
            notify_register_dispatch("dev.paneflip.fingers", &fingersToken, queue, ^(int token) { if (fingersDown()) touchedAt = now(); else liftedAt = now(); });
            notify_register_check("dev.paneflip.dockPayload.zoneHeld", &heldToken);
            notify_register_dispatch("dev.paneflip.zoneOnlyGesture", &zoneOnlyToken, queue, ^(int token) { readZoneOnly(); });
            // What an earlier Dock kept out and did not give back: now, and again once the loader has shared the pages with this Dock.
            static int areaToken;
            notify_register_dispatch("dev.paneflip.dockPayload.area", &areaToken, queue, ^(int token) {
                readPages();
                readZoneOnly();
                if (!heldZone) giveBackLeftovers();
            });
            readPages();
            readZoneOnly();
            giveBackLeftovers();
            prepareZone();
            setHeld(NO);
            dispatch_async(dispatch_get_main_queue(), ^{
                watchRestores();
                // A Dock that began before the app is the one the app is about to restart: it only slides off the screen (and back, if no restart comes).
                // A Dock that began after it is the one the payload arranges (the restart's, or one the system made later). The Dock's age alone
                // could not tell: a Dock younger than the old 20 s bound (just restarted by a previous run) was arranged and shown as well.
                // The rule is binding, macos/DECISIONS.md: when the Dock began and when the app came to put its payload in (its owner file), never the Dock's age alone (it is only the fallback
                // when a time cannot be read). Not the app's own start: one run over another waits until the earlier one's watcher has restarted the Dock, which is then the younger of the two. The app side's same decision is `DockStartOrder`.
                double dockStart = startTimeOf(getpid()), appStart = owner ? [NSFileManager.defaultManager attributesOfItemAtPath:ownerFile() error:nil].fileModificationDate.timeIntervalSince1970 : 0;
                BOOL replacing = appStart ? dockStart < appStart : dockAge() > 20;
                if (replacing) {
                    DockZoneGroupsGoodbye();
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ DockZoneGroupsSlideBack(); });
                } else DockZoneGroupsStart();
            });
            os_log_info(payloadLog(), "started in Dock (pid %d)", getpid());
        });
    }
}
