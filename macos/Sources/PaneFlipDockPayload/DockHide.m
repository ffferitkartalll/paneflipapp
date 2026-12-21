#import "DockHide.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <CoreGraphics/CoreGraphics.h>
#import "DockWindowAlpha.h"
#import <os/log.h>

static NSString *const reason = @"PaneFlip";
/// The visibility objects hidden here. Taking away a hiding that was not made throws in the Dock, so only these are given back.
static NSMutableArray *held;

static BOOL hidesItself(void) {
    return [CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("autohide"), CFSTR("com.apple.dock"))) boolValue];
}

void DockSlideAway(NSArray *bars) {
    if (hidesItself()) return;
    if (!held) held = [NSMutableArray array];
    SEL visibility = sel_registerName("visibilityController"), force = sel_registerName("forceDockHiddenWithReason:");
    for (id bar in bars) {
        if (![bar respondsToSelector:visibility]) continue;
        id object = ((id (*)(id, SEL))objc_msgSend)(bar, visibility);
        if (!object || ![NSStringFromClass([object class]) isEqualToString:@"DockVisibility"] || ![object respondsToSelector:force]) continue;
        if ([held indexOfObjectIdenticalTo:object] != NSNotFound) continue;
        @try {
            ((void (*)(id, SEL, id))objc_msgSend)(object, force, reason);
            [held addObject:object];
            // A second bar's animation thread sleeps until something wakes it.
            id thread = [bar respondsToSelector:sel_registerName("animationThread")] ? ((id (*)(id, SEL))objc_msgSend)(bar, sel_registerName("animationThread")) : nil;
            if ([thread respondsToSelector:sel_registerName("wakeup")]) ((void (*)(id, SEL))objc_msgSend)(thread, sel_registerName("wakeup"));
        } @catch (id exception) { os_log_error(OS_LOG_DEFAULT, "PaneFlip: sliding a bar away threw %{public}@", exception); }
    }
}

static NSMutableDictionary<NSNumber *, NSNumber *> *veiled;   // window -> the alpha it had
static NSMutableDictionary<NSNumber *, NSValue *> *moved;     // window -> the place it had

void DockVeilWindows(void) {
    int connection;
    DockSetAlpha setAlpha;
    if (!DockWindowAlpha(&connection, &setAlpha)) return;
    if (!veiled) veiled = [NSMutableDictionary dictionary];
    int level = CGWindowLevelForKey(kCGDockWindowLevelKey);
    for (NSDictionary *window in CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID))) {
        float alpha = [window[(id)kCGWindowAlpha] floatValue];
        NSNumber *number = window[(id)kCGWindowNumber];
        if ([window[(id)kCGWindowOwnerPID] intValue] != getpid() || [window[(id)kCGWindowLayer] intValue] != level || alpha <= 0 || veiled[number]) continue;
        veiled[number] = @(alpha);
        setAlpha(connection, number.unsignedIntValue, 0);
    }
}

static CGError (*moveWindow)(int, uint32_t, CGPoint *);

static void unveilWindows(void) {
    int connection;
    DockSetAlpha setAlpha;
    if (veiled.count && DockWindowAlpha(&connection, &setAlpha)) {
        for (NSNumber *number in moved) { CGPoint place = moved[number].pointValue; moveWindow(connection, number.unsignedIntValue, &place); }
        for (NSNumber *number in veiled) setAlpha(connection, number.unsignedIntValue, veiled[number].floatValue);
    }
    [moved removeAllObjects];
    [veiled removeAllObjects];
}

void DockSlideAwayByHand(NSArray<NSNumber *> *displays) {
    int connection;
    DockSetAlpha setAlpha;
    if (!displays.count || hidesItself() || !DockWindowAlpha(&connection, &setAlpha)) return;
    if (!moveWindow) moveWindow = dlsym(RTLD_DEFAULT, "SLSMoveWindow");
    if (!moveWindow) return;
    if (!veiled) veiled = [NSMutableDictionary dictionary];
    if (!moved) moved = [NSMutableDictionary dictionary];
    int level = CGWindowLevelForKey(kCGDockWindowLevelKey);
    NSMutableArray<NSDictionary *> *windows = [NSMutableArray array];
    for (NSDictionary *window in CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID))) {
        float alpha = [window[(id)kCGWindowAlpha] floatValue];
        CGRect bounds = CGRectZero;
        if ([window[(id)kCGWindowOwnerPID] intValue] != getpid() || [window[(id)kCGWindowLayer] intValue] != level || alpha <= 0
            || !CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds], &bounds)) continue;
        for (NSNumber *display in displays) {
            if (!CGRectContainsPoint(CGDisplayBounds(display.unsignedIntValue), CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds)))) continue;
            NSNumber *number = window[(id)kCGWindowNumber];
            if (veiled[number]) break;
            veiled[number] = @(alpha);
            moved[number] = [NSValue valueWithPoint:bounds.origin];
            [windows addObject:@{@"number": number, @"alpha": @(alpha), @"origin": [NSValue valueWithPoint:bounds.origin]}];
            break;
        }
    }
    if (!windows.count) return;
    const int steps = 18;   // 16 ms each
    // A bar window is as large as its display; the bar stands at its foot, so this is far enough to leave the screen.
    const double slideDistance = 220;
    __block int step = 0;
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, 16 * NSEC_PER_MSEC, NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer, ^{
        double progress = (double)++step / steps, eased = progress * progress * (3 - 2 * progress);
        double fade = progress < 0.6 ? 1 : 1 - (progress - 0.6) / 0.4;   // gone when it has left the screen
        for (NSDictionary *window in windows) {
            CGPoint place = [window[@"origin"] pointValue];
            place.y += slideDistance * eased;
            uint32_t number = [window[@"number"] unsignedIntValue];
            moveWindow(connection, number, &place);
            setAlpha(connection, number, [window[@"alpha"] floatValue] * fade);
        }
        if (step >= steps) dispatch_source_cancel(timer);
    });
    dispatch_resume(timer);
}

void DockSlideBack(void) {
    unveilWindows();
    SEL remove = sel_registerName("removeForceDockHiddenWithReason:");
    for (id object in [held copy]) {
        @try { ((void (*)(id, SEL, id))objc_msgSend)(object, remove, reason); }
        @catch (id exception) { os_log_error(OS_LOG_DEFAULT, "PaneFlip: sliding a bar back threw %{public}@", exception); }
    }
    [held removeAllObjects];
}
