#import "DockOwnKept.h"
#import "DockOwnKeptEntries.h"
#import <objc/runtime.h>
#import <os/log.h>

static CFStringRef const own = CFSTR("dev.paneflip.dock");
static CFStringRef const probe = CFSTR("paneflip-probe");
static BOOL redirected, closed;

static BOOL among(CFStringRef key, NSArray *keys) { return [keys containsObject:(__bridge NSString *)key]; }
// Read and saved in ours; only saved there (what the Dock writes beside its lists, and the managed lists): the user's domain is not written.
static CFStringRef domainFor(CFStringRef key, CFStringRef domain, BOOL write) {
    if (!key || !domain || !CFEqual(domain, CFSTR("com.apple.dock"))) return domain;
    if (among(key, @[@"persistent-apps", @"persistent-others", @"recent-apps", (__bridge NSString *)probe])) return own;
    return write && among(key, @[@"static-apps", @"static-others", @"mod-count", @"version"]) ? own : domain;
}
/// A list that was never written: the Dock takes a missing list for a new account and fills it. The folders and recent apps are copied from the user's
/// once; the kept apps never.
static void seed(void) {
    for (NSString *key in @[@"persistent-apps", @"persistent-others", @"recent-apps"]) {
        if (CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, own))) continue;
        NSArray *users = [key isEqualToString:@"persistent-apps"] ? nil
            : CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, CFSTR("com.apple.dock")));
        CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFArrayRef)(users ?: @[]), own);
    }
    CFPreferencesAppSynchronize(own);
}

/// A list as it is saved and read, without PaneFlip's own spacers and with no app both kept and recent.
static NSArray *cleaned(CFStringRef key, NSArray *list) {
    if (CFEqual(key, CFSTR("persistent-apps"))) return DockOwnKeptEntries(list);
    if (CFEqual(key, CFSTR("recent-apps"))) return DockOwnKeptRecents(list, DockOwnKeptApps());
    return CFEqual(key, CFSTR("persistent-others")) ? DockOwnKeptWithoutSpacers(list) : list;
}

// `CFPreferencesCopyAppValue` and `CFPreferencesSetAppValue` go through these two methods of CoreFoundation, so no memory of the Dock is written.
static CFTypeRef (*oldCopy)(id, SEL, CFStringRef, CFStringRef, CFStringRef, CFURLRef);
static CFTypeRef copyValue(id self, SEL _cmd, CFStringRef key, CFStringRef domain, CFStringRef container, CFURLRef url) {
    CFStringRef from = domainFor(key, domain, NO);
    CFTypeRef value = oldCopy(self, _cmd, key, from, container, url);
    // Also on the way out: a list saved with spacers in it is read without them.
    if (from != domain && value) value = CFBridgingRetain(cleaned(key, CFBridgingRelease(value)));
    return value;
}
static void (*oldSet)(id, SEL, const void *, CFStringRef, CFStringRef, CFStringRef, CFURLRef);
static void setValue(id self, SEL _cmd, const void *value, CFStringRef key, CFStringRef domain, CFStringRef container, CFURLRef url) {
    CFStringRef to = domainFor(key, domain, YES);
    if (closed && to != domain) return;
    CFTypeRef clean = to != domain && value ? CFBridgingRetain(cleaned(key, (__bridge NSArray *)value)) : NULL;   // held until it is written
    oldSet(self, _cmd, clean ?: value, key, to, container, url);
    if (clean) CFRelease(clean);
}

BOOL DockOwnKeptRedirect(void) {
    static BOOL tried;
    if (tried) return redirected;
    tried = YES;
    Class preferences = objc_getClass("_CFXPreferences");
    Method copy = class_getInstanceMethod(preferences, sel_registerName("copyAppValueForKey:identifier:container:configurationURL:"));
    Method set = class_getInstanceMethod(preferences, sel_registerName("setValue:forKey:appIdentifier:container:configurationURL:"));
    if (copy && set) {
        seed();   // before the reads are turned: it reads the user's
        // The writes first: a list read from ours must never be saved to the user's.
        oldSet = (void *)method_setImplementation(set, (IMP)setValue);
        oldCopy = (void *)method_setImplementation(copy, (IMP)copyValue);
        // Seen to work before anything is saved, with a key of no meaning: written as the Dock's, it must be found in ours.
        CFPreferencesSetAppValue(probe, kCFBooleanTrue, CFSTR("com.apple.dock"));
        redirected = CFBridgingRelease(CFPreferencesCopyAppValue(probe, own)) != nil;
    }
    os_log_info(os_log_create("PaneFlip", "dockPayload"), "groups: the kept apps are PaneFlip's own list: %d", redirected);
    return redirected;
}

BOOL DockOwnKeptRedirected(void) { return redirected; }
void DockOwnKeptOpen(BOOL open) { closed = !open; }

static NSString *bundleOfEntry(id entry) {
    id bundle = [entry isKindOfClass:[NSDictionary class]] ? entry[@"tile-data"][@"bundle-identifier"] : nil;
    return [bundle isKindOfClass:[NSString class]] ? bundle : nil;
}
static NSArray *listed(void) { return CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("persistent-apps"), own)); }

NSArray<NSString *> *DockOwnKeptApps(void) {
    NSMutableArray<NSString *> *apps = [NSMutableArray array];
    for (id entry in listed()) if (bundleOfEntry(entry)) [apps addObject:bundleOfEntry(entry)];
    return apps;
}

void DockOwnZonedNow(NSSet<NSString *> *zoned) {
    NSMutableSet<NSString *> *gone = [NSMutableSet setWithArray:CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("zoned-apps"), own)) ?: @[]];
    [gone minusSet:zoned];
    if (gone.count) {
        NSPredicate *stays = [NSPredicate predicateWithBlock:^BOOL(id entry, NSDictionary *bindings) { return ![gone containsObject:bundleOfEntry(entry) ?: @""]; }];
        CFPreferencesSetAppValue(CFSTR("persistent-apps"), (__bridge CFArrayRef)[listed() filteredArrayUsingPredicate:stays], own);
    }
    CFPreferencesSetAppValue(CFSTR("zoned-apps"), (__bridge CFArrayRef)zoned.allObjects, own);
    CFPreferencesAppSynchronize(own);
}
