// Loaded into every Dock that starts while the app runs (`DockPreloadJob`), before its `main`: the Dock's lists are PaneFlip's from its first read, the
// payload is put in as soon as the Dock stands (the helper of `ProcessDockPayloadInstaller` is the way for a Dock that did not get it), and the Dock's bar
// windows are kept out of sight until the payload has arranged them, so that the Dock is seen once, as it will stay.
#import "DockKnown.h"
#import "DockOwnKept.h"
#import <CoreGraphics/CoreGraphics.h>
#import "DockWindowAlpha.h"
#import <notify.h>
#import <libproc.h>
#import <objc/runtime.h>
#import <os/log.h>
#import <sys/stat.h>

/// The owner file's lines: the process that asked, and its executable.
static NSArray<NSString *> *ownerLines(void) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/owner"];
    return [[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"];
}

/// Whether the app that asked runs: its process and executable, as the payload's owner file names them.
static BOOL ownerAlive(void) {
    NSArray<NSString *> *lines = ownerLines();
    char actual[PROC_PIDPATHINFO_MAXSIZE] = {0}, running[PATH_MAX] = {0}, named[PATH_MAX] = {0};
    return lines.count > 1 && proc_pidpath(lines[0].intValue, actual, sizeof(actual)) > 0 && realpath(actual, running)
        && realpath(lines[1].fileSystemRepresentation, named) && strcmp(running, named) == 0;
}

/// The payload beside the app's executable, as the helper finds it beside itself.
static BOOL payloadPath(char *path) {
    NSArray<NSString *> *lines = ownerLines();
    char resolved[PATH_MAX] = {0};
    if (lines.count < 2 || !realpath(lines[1].fileSystemRepresentation, resolved)) return NO;
    char *slash = strrchr(resolved, '/');
    const char *name = "PaneFlipDockPayload.dylib";
    if (!slash || (size_t)(slash - resolved) + 1 + strlen(name) + 1 > sizeof(resolved)) return NO;
    strcpy(slash + 1, name);
    struct stat info;
    if (stat(resolved, &info) != 0 || !S_ISREG(info.st_mode)) return NO;
    strcpy(path, resolved);
    return YES;
}

static volatile BOOL mainRuns;   // set on the main queue: the Dock's run loop runs

/// The Dock's bar windows seen and put to alpha 0, with the alpha the Dock wants for each. Only on `veilQueue`.
static NSMutableDictionary<NSNumber *, NSNumber *> *veiled;
static dispatch_queue_t veilQueue;
static BOOL unveiled;
static DockSetAlpha setAlpha;
static int connection;

/// Windows seen by an earlier look (only on `veilQueue`): a look asks for the description of the new ones and of this process's bar windows only.
static NSMutableSet<NSNumber *> *seen, *ours;   // ours: the Dock-level windows of this process, asked again at every look

/// Every look (5 ms): the bar windows (the Dock's own, at the Dock's level) that show are put to alpha 0, a second bar's too, and one the Dock raises again.
static void veil(void) {
    if (!setAlpha && !DockWindowAlpha(&connection, &setAlpha)) { unveiled = YES; return; }   // nothing hidden that cannot be shown
    int level = CGWindowLevelForKey(kCGDockWindowLevelKey);
    CFArrayRef all = CGWindowListCreate(kCGWindowListOptionAll, kCGNullWindowID);   // plain window numbers, not objects
    if (!all) return;
    CFMutableArrayRef ask = CFArrayCreateMutable(NULL, 0, NULL);
    for (NSNumber *number in ours) CFArrayAppendValue(ask, (const void *)(uintptr_t)number.unsignedIntValue);
    for (CFIndex i = 0; i < CFArrayGetCount(all); i++) {
        uintptr_t window = (uintptr_t)CFArrayGetValueAtIndex(all, i);
        if ([seen containsObject:@(window)]) continue;
        [seen addObject:@(window)];
        CFArrayAppendValue(ask, (const void *)window);
    }
    CFRelease(all);
    BOOL none = CFArrayGetCount(ask) == 0;
    CFArrayRef described = none ? NULL : CGWindowListCreateDescriptionFromArray(ask);
    CFRelease(ask);
    if (!described) return;
    for (NSDictionary *window in CFBridgingRelease(described)) {
        float alpha = [window[(id)kCGWindowAlpha] floatValue];
        if ([window[(id)kCGWindowOwnerPID] intValue] != getpid() || [window[(id)kCGWindowLayer] intValue] != level) continue;
        NSNumber *number = window[(id)kCGWindowNumber];
        [ours addObject:number];
        if (alpha <= 0) continue;
        veiled[number] = @(alpha);
        setAlpha(connection, number.unsignedIntValue, 0);
    }
}

/// Shows what was kept out of sight, once: when the payload says it has arranged the bars, when it could not be loaded, or after two seconds at the most.
static void unveil(void) {
    if (unveiled) return;
    unveiled = YES;
    for (NSNumber *number in veiled) setAlpha(connection, number.unsignedIntValue, veiled[number].floatValue);
    os_log_info(os_log_create("PaneFlip", "dockPayload"), "the Dock is shown (%lu bar windows kept out of sight)", (unsigned long)veiled.count);
}

/// Looks every 5 ms, from the Dock's run loop on (nothing of the window server before it), for 2 s at most.
static void veilLook(int looks) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_MSEC), veilQueue, ^{
        if (unveiled) return;
        if (looks <= 0) { unveil(); return; }
        if (mainRuns) veil();
        veilLook(looks - 1);
    });
}

static void startVeil(void) {
    veiled = [NSMutableDictionary dictionary];
    seen = [NSMutableSet set];
    ours = [NSMutableSet set];
    veilQueue = dispatch_queue_create("PaneFlip.dockVeil", DISPATCH_QUEUE_SERIAL);
    static int token;
    notify_register_dispatch("dev.paneflip.dockPayload.reveal", &token, veilQueue, ^(int t) { unveil(); });
    veilLook(400);
}

/// Looks every 0.1 s, for 4 s at most, and loads the payload once the Dock's main queue runs, the classes the payload swaps are there and half a second has passed. After the 4 s
/// nothing is done here: the app's service puts it in with the helper then (a library loaded twice is run once).
static void loadPayloadWhenStanding(int looks) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL classes = YES;
        for (NSString *name in @[@"DockBar", @"DOCKSpacerTile", @"DOCKFileTile", @"DragController", @"DockAppEventHandler", @"BackgroundEventsController", @"Tile"])
            classes = classes && objc_getClass(name.UTF8String) != NULL;
        if (!(mainRuns && classes && looks <= 35)) {   // not before half a second: the helper never came sooner than the Dock's start-up
            if (looks > 0) loadPayloadWhenStanding(looks - 1);
            else if (veilQueue) dispatch_async(veilQueue, ^{ unveil(); });
            return;
        }
        char path[PATH_MAX] = {0};
        if (!ownerAlive() || !payloadPath(path)) { if (veilQueue) dispatch_async(veilQueue, ^{ unveil(); }); return; }
        BOOL loaded = dlopen(path, RTLD_NOW) != NULL;
        os_log_info(os_log_create("PaneFlip", "dockPayload"), "the Dock stands, loading the payload: %d", loaded);
        if (!loaded && veilQueue) dispatch_async(veilQueue, ^{ unveil(); });
    });
}

__attribute__((constructor)) static void preload(void) {
    if (strcmp(getprogname(), "Dock")) return;
    unsetenv("DYLD_INSERT_LIBRARIES");   // not for what the Dock starts: this file is arm64e only
    @autoreleasepool {
        if (!ownerAlive()) return;
        DockOwnKeptRedirect();
        dispatch_async(dispatch_get_main_queue(), ^{ mainRuns = YES; });   // runs once the Dock's run loop does
        // Only a Dock the payload knows is hidden: any other is left alone and loads no payload that arranges it.
        if (DockIsKnown()) startVeil();
        loadPayloadWhenStanding(40);
    }
}
