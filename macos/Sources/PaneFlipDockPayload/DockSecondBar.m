// Runs inside the Dock. See DockSecondBar.h. A bar made here cannot be unmade: it ends with the Dock, which the app restarts when it ends.
#import "DockSecondBar.h"
#import "DockImage.h"
#import "DockOwnKept.h"
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <os/log.h>
#import <notify.h>

static NSMutableArray *bars;
static void **global;
static uint8_t *gate;
static void *home; // the Dock's own bar

// The global is another bar's while that bar's events are worked out. This happens on two threads, so it is not saved and put back: it is the Dock's own again when the last one is done.
static int borrowed;
// Until then the global stays the Dock's own: a drag out of its bar is being ended, partly after the event and on other threads.
static CFAbsoluteTime homeUntil;
static void borrow(id bar) {
    @synchronized(bars) {
        borrowed++;
        if (CFAbsoluteTimeGetCurrent() < homeUntil) *global = home;
        else if (bar) *global = (__bridge void *)bar;
        // An icon dragged out of a second bar holds the global for that bar until it is let go: over the Dock's own bar it is the Dock's own again.
        else if (CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft)) *global = home;
    }
}
static void giveBack(void) {
    @synchronized(bars) { if (!--borrowed) *global = home; }
}

void DockBarsAs(id bar, void (NS_NOESCAPE ^work)(void)) {
    if (!bars.count) return work();
    @synchronized(bars) { borrowed++; *global = (__bridge void *)bar; }
    work();
    giveBack();
}

static void tell(id object, const char *selector) { ((void (*)(id, SEL))objc_msgSend)(object, sel_registerName(selector)); }
static id ivar(id object, const char *name) {
    Ivar var = class_getInstanceVariable(object_getClass(object), name);
    return var ? *(__unsafe_unretained id *)(void *)((uintptr_t)(__bridge void *)object + ivar_getOffset(var)) : nil;
}
static CGDirectDisplayID displayOf(id bar) { return [[ivar(bar, "display") valueForKey:@"identifier"] unsignedIntValue]; }

static id target;
static id mainDisplay(id self, SEL _cmd) { return target; }

// The session has one Dock rect (the space kept free for the Dock): only the Dock's own bar may set it.
static void (*oldRectChange)(id, SEL, void *, CGRect, BOOL);
static void rectChange(id self, SEL _cmd, void *context, CGRect metrics, BOOL inLoop) {
    if ([bars indexOfObjectIdenticalTo:self] == NSNotFound) oldRectChange(self, _cmd, context, metrics, inLoop);
}

// The Dock's event handlers ask the global for their bar: while the pointer is on a second bar's display, the global is that bar.
static uintptr_t (*oldMouse)(id, SEL, void *, uintptr_t);
// The Dock has one mouse handler, and whether the pointer is in "the" bar is a flag of it (its first ivar): each bar has its own value of it, or a bar
// entered after another one is never told the pointer came. `entered` holds the second bars whose flag is set, `ownEntered` the Dock's own bar's.
static NSHashTable *entered;
static uint8_t ownEntered;
static uint8_t *flag;
static id flagOf; // whose value stands in the handler now; nil: the Dock's own bar's
static void loadFlag(id bar) {
    if (bar == flagOf) return;
    if (flagOf) { if (*flag) [entered addObject:flagOf]; else [entered removeObject:flagOf]; } else ownEntered = *flag;
    *flag = bar ? [entered containsObject:bar] : ownEntered;
    flagOf = bar;
}
static uintptr_t mouseIn(id bar, id self, SEL _cmd, void *event, uintptr_t type) {
    borrow(bar);
    id handler = ivar(self, "_dockBarMouseEventHandler") ?: ((id (*)(id, SEL))objc_msgSend)(self, sel_registerName("dockBarMouseEventHandler"));
    if (handler) { flag = (uint8_t *)(__bridge void *)handler + 8; loadFlag(bar); }
    uintptr_t result = oldMouse(self, _cmd, event, type);
    giveBack();
    return result;
}
// The Dock is told of the pointer leaving its own bar; over a second bar its events just stop. While the pointer is in one, the moves are listened to until it is out.
static CFMachPortRef tap;
static id watched;
static CGEventRef moved(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
    CGPoint at = CGEventGetLocation(event);
    if (!tap || CGRectContainsPoint([[watched valueForKey:@"inBarRect"] rectValue], at)) return event;
    CFMachPortInvalidate(tap);
    CFRelease(tap);
    tap = NULL;
    [watched setValue:@NO forKey:@"myInBar"];
    loadFlag(nil);
    [entered removeObject:watched];
    ((BOOL (*)(id, SEL, CGPoint))objc_msgSend)(watched, sel_registerName("postMouseLeaveAtLocation:"), at);
    tell(ivar(watched, "animationThread"), "wakeup");
    watched = nil;
    return event;
}
static void watchLeave(id bar) {
    if (tap || ![[bar valueForKey:@"myInBar"] boolValue]) return;
    tap = CGEventTapCreate(kCGSessionEventTap, kCGTailAppendEventTap, kCGEventTapOptionListenOnly, CGEventMaskBit(kCGEventMouseMoved), moved, NULL);
    if (!tap) return;
    watched = bar;
    CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, tap, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
    CFRelease(source);
}
static id last; // the second bar the pointer was last over; nil: the Dock's own
static id dragFrom; // the bar an icon is being dragged out of
void DockBarsDragFrom(id bar) {
    @synchronized(bars) { dragFrom = bar; }
}
static uintptr_t mouse(id self, SEL _cmd, void *event, uintptr_t type) {
    CGEventRef now = CGEventCreate(NULL);
    CGPoint at = CGEventGetLocation(now);
    CFRelease(now);
    id under = nil;
    for (id bar in bars) if (CGRectContainsPoint(CGDisplayBounds(displayOf(bar)), at)) under = bar;
    // The bar the pointer has left hears of it first, or its label stays.
    if (under != last) mouseIn(last, self, _cmd, event, 9); // 9: the pointer is out
    last = under;
    id of = under;
    // The button coming up ends a drag out of the Dock's own bar in that bar, wherever the pointer is: ended for another display, the bar hears no pointer any more.
    if (type == 2) @synchronized(bars) {
        if (dragFrom && (__bridge void *)dragFrom == home) {
            of = nil;
            *global = home;
            homeUntil = CFAbsoluteTimeGetCurrent() + 1;
        }
        dragFrom = nil;
    }
    uintptr_t result = mouseIn(of, self, _cmd, event, type);
    if (under) watchLeave(under);
    return result;
}

// The Dock moves its own bar to another display when that bar hears of the pointer coming there (right after an icon of it was let go over a second bar): a display with a bar needs none.
static BOOL (*oldElsewhere)(id, SEL, CGPoint);
static BOOL elsewhere(id self, SEL _cmd, CGPoint at) {
    for (id bar in bars) if (CGRectContainsPoint(CGDisplayBounds(displayOf(bar)), at)) return NO;
    return oldElsewhere(self, _cmd, at);
}

// The Dock's process gets mouse events from one rect, and every bar sets it to its own as it draws: only a rect on the display under the pointer stands.
// What each display's bar last set is kept, and is set again when the pointer comes to that display.
static void (*oldShape)(id, SEL, uint32_t, CGRect);
static NSMutableDictionary<NSNumber *, NSArray *> *shapes; // by display: who set it (each bar has its own), mask, rect
static void shape(id self, SEL _cmd, uint32_t mask, CGRect rect) {
    CGEventRef now = CGEventCreate(NULL);
    CGPoint at = CGEventGetLocation(now);
    CFRelease(now);
    CGDirectDisplayID under = kCGNullDirectDisplay, of = kCGNullDirectDisplay;
    NSMutableArray *all = [bars mutableCopy];
    [all addObject:(__bridge id)home];
    for (id bar in all) {
        CGRect bounds = CGDisplayBounds(displayOf(bar));
        if (CGRectContainsPoint(bounds, at)) under = displayOf(bar);
        if (CGRectIntersectsRect(bounds, rect)) of = displayOf(bar);
    }
    if (of != kCGNullDirectDisplay) {
        @synchronized(shapes) { shapes[@(of)] = @[self, @(mask), [NSValue valueWithRect:rect]]; }
        if (under != kCGNullDirectDisplay && of != under) return;
    }
    oldShape(self, _cmd, mask, rect);
}

// The Dock has one set of rects that its bars' mouse events come from, and the bar that set them last has them: the bar of the display under the pointer
// sets them when the pointer comes to that display (also with an icon dragged), and again (`force`) when its tiles have changed.
void DockBarsAim(BOOL force) {
    static id aimed;
    if (!bars.count) return;
    CGEventRef now = CGEventCreate(NULL);
    CGPoint at = CGEventGetLocation(now);
    CFRelease(now);
    id under = nil, own = (__bridge id)home;
    if (CGRectContainsPoint(CGDisplayBounds(displayOf(own)), at)) under = own;
    for (id bar in bars) if (CGRectContainsPoint(CGDisplayBounds(displayOf(bar)), at)) under = bar;
    if (!under || (under == aimed && !force)) return;
    aimed = under;
    tell(under, "updateDigTrackingRects");
    NSArray *set;
    @synchronized(shapes) { set = shapes[@(displayOf(under))]; }
    if (set) return oldShape(set[0], sel_registerName("setMask:shape:"), [set[1] unsignedIntValue], [set[2] rectValue]);
    // A bar that has not drawn since it is listened to has set none yet: it draws once.
    tell(under, "modeChangedFromHiddenToNormal");
    tell(ivar(under, "animationThread"), "wakeup");
}
static CFMachPortRef aim;
static CGEventRef aimMoved(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) CGEventTapEnable(aim, true);
    else dispatch_async(dispatch_get_main_queue(), ^{ DockBarsAim(NO); });
    return event;
}

// The pointer coming onto a bar is worked out later, off the event: that work asks the global too.
static uintptr_t (*oldEnter)(id, SEL, uintptr_t, uintptr_t);
static uintptr_t enter(id self, SEL _cmd, uintptr_t event, uintptr_t context) {
    if ([bars indexOfObjectIdenticalTo:self] == NSNotFound) return oldEnter(self, _cmd, event, context);
    borrow(self);
    uintptr_t result = oldEnter(self, _cmd, event, context);
    giveBack();
    return result;
}

// No bar saves its tiles while there are several: the preference keys are the session's, and each bar holds only its own display's list.
// The Dock's own bar saves once its kept apps go to PaneFlip's list; a second bar never does.
static BOOL saves(id bar) { return DockOwnKeptRedirected() && (__bridge void *)bar == home; }
static void (*oldMakeDirty)(id, SEL);
static void makeDirty(id self, SEL _cmd) { if (saves(self)) oldMakeDirty(self, _cmd); }
static void (*oldTerminate)(id, SEL);
static void terminate(id self, SEL _cmd) {
    if (!saves(self)) {
        if (!gate) return;   // macOS 26: a bar's end is its last saving and nothing else
        *gate |= 0x1f;
    }
    oldTerminate(self, _cmd);
}

// A tile's menu is another process's, and the Dock works out its end (the tile stops being dimmed) off any event: the global is the menu's bar until then.
static void (*oldMenuOpen)(id, SEL, void *);
static void (*oldMenuClose)(id, SEL);
static id menuOf;
static int menus; // a menu opened before the last one's end was worked out keeps the global
static void menuOpen(id self, SEL _cmd, void *contexts) {
    dispatch_block_t hold = ^{
        menus++;
        if (!menuOf && last) borrow(menuOf = last);
    };
    if (NSThread.isMainThread) hold(); else dispatch_sync(dispatch_get_main_queue(), hold);
    oldMenuOpen(self, _cmd, contexts);
}
static void menuClose(id self, SEL _cmd) {
    oldMenuClose(self, _cmd);
    dispatch_async(dispatch_get_main_queue(), ^{
        int closed = menus;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
            if (!menuOf || closed != menus) return;
            menuOf = nil;
            giveBack();
        });
    });
}

/// Hooks a method and keeps the old implementation in `slot` first: the Dock's threads call the hook the moment it stands, and one that finds its slot still empty calls a null pointer (the Dock crashed so at start).
static void *swap(Class of, const char *selector, IMP with, void **slot) {
    Method method = class_getInstanceMethod(of, sel_registerName(selector));
    if (!method) return NULL;
    *slot = (void *)method_getImplementation(method);
    method_setImplementation(method, with);
    return *slot;
}

static id make(id mainBar, CGDirectDisplayID display) {
    id env = ivar(mainBar, "environment"), spaces = ivar(mainBar, "spaces"), modes = ivar(mainBar, "processUIModeManager"), minimized = ivar(mainBar, "minimizedWindowList");
    id displays = [env valueForKey:@"displays"];
    Method main = class_getInstanceMethod(object_getClass(displays), sel_registerName("main"));
    // macOS 26's bar takes no list of the minimized windows, and a display's descriptor is asked for without the word on spaces.
    SEL withList = sel_registerName("initWithEnvironment:spaces:processUIModeManager:minimizedWindowList:"), withSpan = sel_registerName("descriptorForDisplay:spacesSpansDisplays:");
    BOOL takesList = [mainBar respondsToSelector:withList];
    if (!env || !spaces || !modes || (takesList && !minimized) || !main) return nil;
    target = ((id (*)(id, SEL, uint32_t, BOOL))objc_msgSend)(displays, [displays respondsToSelector:withSpan] ? withSpan : sel_registerName("descriptorForDisplay:"), display, NO);
    if (!target) return nil;
    // A bar takes its display from `main` while it is made.
    IMP old = method_setImplementation(main, (IMP)mainDisplay);
    id bar = ((id (*)(id, SEL, id, id, id, id))objc_msgSend)([object_getClass(mainBar) alloc], takesList ? withList : sel_registerName("initWithEnvironment:spaces:processUIModeManager:"), env, spaces, modes, minimized);
    method_setImplementation(main, old);
    if (!bar) return nil;
    [bars addObject:bar];
    tell(bar, "activate");
    tell(ivar(bar, "animationThread"), "start");
    tell(bar, "modeChangedFromHiddenToNormal");
    tell(ivar(bar, "animationThread"), "wakeup");
    return bar;
}

NSArray *DockBarsMade(void) { return [bars copy] ?: @[]; }
NSArray<NSNumber *> *DockBarsDisplays(void) {
    NSMutableArray *displays = [NSMutableArray array];
    for (id bar in bars) [displays addObject:@(displayOf(bar))];
    return displays;
}

BOOL DockBarsStopSaving(uintptr_t barAt, uintptr_t gateAt) {
    if (oldTerminate) return YES;
    intptr_t slide = DockSlide();
    global = (void **)(barAt + slide);
    gate = gateAt ? (uint8_t *)(gateAt + slide) : NULL;
    id mainBar = (__bridge id)(home = *global);
    if (!mainBar) return NO;
    Class barClass = object_getClass(mainBar);
    if (!class_getInstanceMethod(barClass, sel_registerName("makeDirty"))) return NO;
    swap(barClass, "terminate", (IMP)terminate, (void **)&oldTerminate);
    if (oldTerminate) swap(barClass, "makeDirty", (IMP)makeDirty, (void **)&oldMakeDirty);
    return oldMakeDirty != NULL;
}

NSArray *DockSecondBars(uintptr_t barAt, uintptr_t gateAt) {
    if (bars) return bars;
    if (!DockBarsStopSaving(barAt, gateAt)) return @[];
    id mainBar = (__bridge id)*global;
    CGDirectDisplayID ids[8];
    uint32_t count = 0;
    CGGetActiveDisplayList(8, ids, &count);
    if (!mainBar || count < 2) return @[];
    // A Dock that ended while bars were being made gets none for two minutes, so that a fault here is not a Dock that crashes again and again: the app quits instead.
    NSString *marker = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/second-bar-starting"];
    NSDate *left = [[NSFileManager defaultManager] attributesOfItemAtPath:marker error:nil].fileModificationDate;
    bars = [NSMutableArray array];
    shapes = [NSMutableDictionary dictionary];
    entered = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    if (left && -left.timeIntervalSinceNow < 120) {
        os_log_error(OS_LOG_DEFAULT, "PaneFlip: second bars not made, the last try did not finish");
        notify_post("dev.paneflip.dockPayload.failed");
        return bars;
    }
    [NSData.data writeToFile:marker atomically:YES];
    Class barClass = object_getClass(mainBar);
    swap(barClass, "animationThreadPostDockRectChangeIfNecessaryWithContext:oldMetrics:withinAnimationLoop:", (IMP)rectChange, (void **)&oldRectChange);
    swap(objc_getClass("DockAppEventHandler"), "handleDockBarEvent:type:", (IMP)mouse, (void **)&oldMouse);
    swap(objc_getClass("DockBarMouseEventHandler"), "_mouseEnteredOnNonDockDisplayAtLocation:", (IMP)elsewhere, (void **)&oldElsewhere);
    swap(barClass, "handleDockEventMouseEnter:", (IMP)enter, (void **)&oldEnter);
    swap(objc_getClass("BackgroundEventsController"), "setMask:shape:", (IMP)shape, (void **)&oldShape);
    Class menuClient = objc_getClass("DockCore.MenuHelperClient");
    if (!swap(menuClient, "menuDidPresentWithContextIDs:", (IMP)menuOpen, (void **)&oldMenuOpen))
        swap(menuClient, "menuWillPopUp", (IMP)menuOpen, (void **)&oldMenuOpen);   // macOS 26: the only word of a menu that opens, without the contexts
    swap(menuClient, "menuDidClose", (IMP)menuClose, (void **)&oldMenuClose);
    if (oldEnter && oldRectChange && oldMouse && oldShape && oldMenuOpen && oldMenuClose) {
        CGDirectDisplayID own = displayOf(mainBar);
        for (uint32_t i = 0; i < count; i++)
            if (ids[i] != own && !CGDisplayMirrorsDisplay(ids[i])) make(mainBar, ids[i]);
    } else notify_post("dev.paneflip.dockPayload.failed");
    if (bars.count && (aim = CGEventTapCreate(kCGSessionEventTap, kCGTailAppendEventTap, kCGEventTapOptionListenOnly, CGEventMaskBit(kCGEventMouseMoved) | CGEventMaskBit(kCGEventLeftMouseDragged), aimMoved, NULL))) {
        CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, aim, 0);
        CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CFRelease(source);
    }
    // The app keeps windows clear of these bars: which displays have one, and which Dock says so.
    NSMutableString *said = [NSMutableString stringWithFormat:@"%d\n", getpid()];
    for (id bar in bars) {
        CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(displayOf(bar));
        if (!uuid) continue;
        [said appendFormat:@"%@\n", CFBridgingRelease(CFUUIDCreateString(NULL, uuid))];
        CFRelease(uuid);
    }
    [said writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/bars"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [[NSFileManager defaultManager] removeItemAtPath:marker error:nil]; });
    return bars;
}
