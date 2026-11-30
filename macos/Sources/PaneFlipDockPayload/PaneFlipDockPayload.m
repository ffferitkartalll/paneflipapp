// Runs inside the Dock. Takes the shadow and the one-point outline off the windows listed in the windows file (in a zone, or about to be placed in one)
// while the owner file names a running process, and puts them back when a window is no longer listed or that process ends.
// It works only on layer-0 windows of regular apps, never on its own (the Dock's) or the owner's.
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#import <libproc.h>
#import <os/log.h>
#include <unistd.h>
#include <sys/stat.h>
#include <notify.h>

typedef int (*MainConnectionIDFunction)(void);
typedef CGError (*GetWindowTagsFunction)(int, uint32_t, uint64_t *, int);
typedef CGError (*SetWindowTagsFunction)(int, uint32_t, uint64_t *, int);
typedef CGError (*ClearWindowTagsFunction)(int, uint32_t, uint64_t *, int);
typedef CGError (*InvalidateWindowShadowFunction)(int, uint32_t);

static const uint64_t noShadowTag = UINT64_C(1) << 3;
static const int64_t tickNanoseconds = 500 * NSEC_PER_MSEC;

static MainConnectionIDFunction mainConnectionID;
static GetWindowTagsFunction getWindowTags;
static SetWindowTagsFunction setWindowTags;
static ClearWindowTagsFunction clearWindowTags;
static InvalidateWindowShadowFunction invalidateWindowShadow;

/// Takes the tag off and makes the window server draw the shadow again at once; without that the shadow comes back only when the window is clicked.
static void putBack(int connection, uint32_t wid) {
    uint64_t tag = noShadowTag;
    clearWindowTags(connection, wid, &tag, 64);
    if (invalidateWindowShadow) invalidateWindowShadow(connection, wid);
}

static dispatch_queue_t queue;
static dispatch_source_t timer;
static NSMutableDictionary<NSNumber *, NSNumber *> *tagged;
static NSMutableDictionary<NSNumber *, NSNumber *> *policies;
static NSMutableSet<NSNumber *> *wanted;
static pid_t journalOwner;
static pid_t owner;
static NSUInteger ticks;
static const NSUInteger fullSweepEvery = 20;   // every 10 s at the 0.5 s tick

static NSString *supportDirectory(void) {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock"];
}
static NSString *ownerFile(void) {
    return [supportDirectory() stringByAppendingPathComponent:@"owner"];
}
static NSString *journalFile(void) {
    return [supportDirectory() stringByAppendingPathComponent:@"tagged"];
}
static NSString *windowsFile(void) {
    return [supportDirectory() stringByAppendingPathComponent:@"windows"];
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

static void logMessage(NSString *message) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("PaneFlip", "dockPayload"); });
    os_log_info(log, "%{public}s", message.UTF8String);
}

/// Reads the process whose windows are worked on. Its path must still be the one the file names, so a reused process identifier is harmless.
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

static NSArray<NSDictionary *> *windowList(BOOL all) {
    CGWindowListOption option = all ? kCGWindowListOptionAll : kCGWindowListOptionOnScreenOnly;
    CFArrayRef list = CGWindowListCopyWindowInfo(option | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
    return list ? CFBridgingRelease(list) : nil;
}

static NSDictionary<NSNumber *, NSNumber *> *liveWindows(NSArray<NSDictionary *> *list) {
    NSMutableDictionary *live = [NSMutableDictionary dictionary];
    for (NSDictionary *info in list) {
        NSNumber *wid = info[(__bridge NSString *)kCGWindowNumber];
        NSNumber *pid = info[(__bridge NSString *)kCGWindowOwnerPID];
        if (wid.unsignedIntValue > 0 && pid.intValue > 0) live[wid] = pid;
    }
    return live;
}

static void saveJournal(void) {
    if (tagged.count == 0) {
        [[NSFileManager defaultManager] removeItemAtPath:journalFile() error:nil];
        return;
    }
    NSMutableString *text = [NSMutableString stringWithFormat:@"%d\n", journalOwner];
    for (NSNumber *wid in tagged) [text appendFormat:@"%@ %@\n", wid, tagged[wid]];
    [text writeToFile:journalFile() atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

/// The windows tagged before a new Dock, if the payload is loaded again: a Dock that starts again has none of the old one's tags,
/// so the windows are tagged again as they are seen. The journal is what lets the payload put the tags back if the owner ended first.
static void loadJournal(void) {
    tagged = [NSMutableDictionary dictionary];
    policies = [NSMutableDictionary dictionary];
    wanted = [NSMutableSet set];
    journalOwner = 0;
    NSString *text = [NSString stringWithContentsOfFile:journalFile() encoding:NSUTF8StringEncoding error:nil];
    if (!text) return;
    NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"];
    if (lines.count < 1) return;
    journalOwner = (pid_t)lines[0].intValue;
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSArray<NSString *> *parts = [lines[i] componentsSeparatedByString:@" "];
        if (parts.count != 2) continue;
        unsigned int wid = (unsigned int)parts[0].intValue;
        pid_t pid = (pid_t)parts[1].intValue;
        if (wid > 0 && pid > 0) tagged[@(wid)] = @(pid);
    }
}

static void restore(void) {
    if (tagged.count == 0) {
        [[NSFileManager defaultManager] removeItemAtPath:journalFile() error:nil];
        return;
    }
    NSArray<NSDictionary *> *list = windowList(YES);
    if (!list) return;
    NSDictionary<NSNumber *, NSNumber *> *live = liveWindows(list);
    int connection = mainConnectionID();
    for (NSNumber *wid in tagged.allKeys) {
        NSNumber *pid = tagged[wid];
        if (!live[wid] || live[wid].intValue != pid.intValue) continue;
        putBack(connection, wid.unsignedIntValue);
    }
    [tagged removeAllObjects];
    [[NSFileManager defaultManager] removeItemAtPath:journalFile() error:nil];
    logMessage(@"restored the windows' shadows");
}

/// The window numbers the app asks for: only windows in a zone get their shadow and outline taken off. A window not in the file is left alone.
static void readWanted(void) {
    [wanted removeAllObjects];
    NSString *text = [NSString stringWithContentsOfFile:windowsFile() encoding:NSUTF8StringEncoding error:nil];
    if (!text) return;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trimmed.length == 0) continue;
        unsigned int wid = trimmed.intValue;
        if (wid > 0) [wanted addObject:@(wid)];
    }
}

static void tick(void) {
    @autoreleasepool {
        if (!readOwner()) {
            if (tagged.count > 0) restore();
            journalOwner = 0;
            return;
        }
        if (journalOwner != owner) {
            if (tagged.count > 0) restore();
            journalOwner = owner;
        }
        BOOL full = ticks++ % fullSweepEvery == 0;
        NSArray<NSDictionary *> *list = windowList(full);
        if (!list) return;
        NSDictionary<NSNumber *, NSNumber *> *live = full ? liveWindows(list) : nil;
        BOOL changed = NO;
        if (full) {
            for (NSNumber *wid in tagged.allKeys) {
                NSNumber *pid = live[wid];
                if (!pid || pid.intValue != tagged[wid].intValue) {
                    [tagged removeObjectForKey:wid];
                    changed = YES;
                }
            }
            NSMutableSet<NSNumber *> *livePIDs = [NSMutableSet setWithArray:live.allValues];
            for (NSNumber *pid in policies.allKeys) {
                if (![livePIDs containsObject:pid]) [policies removeObjectForKey:pid];
            }
        }
        readWanted();
        int connection = mainConnectionID();
        // Put back any window that is no longer in a zone (or no longer a window the app lists), then tag what is asked for.
        for (NSNumber *key in tagged.allKeys) {
            if ([wanted containsObject:key]) continue;
            NSNumber *pid = tagged[key];
            if (live) {
                NSNumber *livePID = live[key];
                if (livePID && livePID.intValue == pid.intValue) putBack(connection, key.unsignedIntValue);
            } else {
                putBack(connection, key.unsignedIntValue);
            }
            [tagged removeObjectForKey:key];
            changed = YES;
        }
        for (NSDictionary *info in list) {
            if ([info[(__bridge NSString *)kCGWindowLayer] intValue] != 0) continue;
            pid_t pid = [info[(__bridge NSString *)kCGWindowOwnerPID] intValue];
            unsigned int wid = [info[(__bridge NSString *)kCGWindowNumber] unsignedIntValue];
            if (wid == 0 || pid <= 0 || pid == getpid() || pid == owner) continue;
            NSNumber *key = @(pid);
            NSNumber *policy = policies[key];
            if (!policy) {
                NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
                policy = @(app ? app.activationPolicy : NSApplicationActivationPolicyProhibited);
                policies[key] = policy;
            }
            if (policy.integerValue != NSApplicationActivationPolicyRegular) continue;
            // Only windows in a zone (or about to be placed in one) are worked on; anything else keeps its normal shadow.
            if (![wanted containsObject:@(wid)]) continue;
            // Re-apply every time: the window server can put a shadow back on focus or reordering while the tag stays readable,
            // and a freshly applied tag is what re-computes the window's shadow. A no-op when nothing changed.
            uint64_t tag = noShadowTag;
            if (setWindowTags(connection, wid, &tag, 64) != kCGErrorSuccess) continue;
            uint64_t after = 0;
            if (getWindowTags(connection, wid, &after, 64) != kCGErrorSuccess || !(after & noShadowTag)) {
                clearWindowTags(connection, wid, &tag, 64);
                continue;
            }
            NSNumber *widKey = @(wid);
            if (!tagged[widKey]) { tagged[widKey] = @(pid); changed = YES; }
        }
        if (changed) saveJournal();
    }
}

__attribute__((constructor)) static void start(void) {
    @autoreleasepool {
        void *skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW);
        if (!skyLight) return;
        mainConnectionID = (MainConnectionIDFunction)dlsym(skyLight, "SLSMainConnectionID");
        getWindowTags = (GetWindowTagsFunction)dlsym(skyLight, "SLSGetWindowTags");
        setWindowTags = (SetWindowTagsFunction)dlsym(skyLight, "SLSSetWindowTags");
        clearWindowTags = (ClearWindowTagsFunction)dlsym(skyLight, "SLSClearWindowTags");
        invalidateWindowShadow = (InvalidateWindowShadowFunction)dlsym(skyLight, "SLSInvalidateWindowShadow");
        if (!mainConnectionID || !getWindowTags || !setWindowTags || !clearWindowTags) return;
        queue = dispatch_queue_create("PaneFlip.dockPayload", DISPATCH_QUEUE_SERIAL);
        writeLoaded();
        dispatch_async(queue, ^{
            loadJournal();
            timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
            dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0), tickNanoseconds, NSEC_PER_SEC / 10);
            dispatch_source_set_event_handler(timer, ^{ tick(); });
            dispatch_resume(timer);
            // The app moved windows (a scroll, a switch): the window server may have given them their shadows back; tag them again now, not at the next tick.
            static int retagToken;
            notify_register_dispatch("dev.paneflip.dockPayload.retag", &retagToken, queue, ^(int token) { tick(); });
            logMessage([NSString stringWithFormat:@"started in Dock (pid %d)", getpid()]);
        });
    }
}
