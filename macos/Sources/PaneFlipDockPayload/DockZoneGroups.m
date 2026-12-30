// Runs inside the Dock. Puts the app tiles of the Dock in groups, one group for each zone, a small spacer at the head of each with the zone's number (and, after another group, the Dock's separator line): the
// Every display has a bar of its own (DockSecondBar.h) with the groups of its zones; the apps that are only in other displays' zones are not in it. In a bar, the
// tiles of the running apps in the groups first, an app in several zones with a copy of its tile in each later group and an app the bar has no tile of with a tile made for it, then the button that hides and shows the group's apps that are not running, with them after it while they are shown, then a spacer and the other tiles as they stand. It acts when the app says (the groups file changed, an app came or went) and once after the Dock starts: nothing is polled.
// A group's number under the pointer moves up and a button stands under it (named as an app's tile is, and without the spacer's menu): a click on it asks the app for that zone's Mission Control. The head of the tiles without a zone has the number 0, and its button is for the Mission Control of all zones.
// Nothing is written to the Dock's preferences (the moves and the added tiles live in the running Dock), so a restarted Dock has the order it always had.
#import "DockZoneGroups.h"
#import "DockShownEntries.h"
#import "DockEditorButtons.h"
#import "DockTooWide.h"
#import "DockHide.h"
#import <notify.h>
#import "DockImage.h"
#import "DockKnown.h"
#import "DockOwnKept.h"
#import "DockHeadCentre.h"
#import "DockRoomWidth.h"
#import "DockZoneRun.h"
#import "DockFinderDrag.h"
#import "DockParkedTile.h"
#import "DockSecondBar.h"
#import <objc/message.h>
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <os/log.h>
#import <dlfcn.h>
#include <notify.h>


static NSString *const reason = @"PaneFlip";
/// System Settings' bundle: its button at the end of every bar, its icon's name and its menu.
static NSString *const systemSettingsBundle = @"com.apple.systempreferences";
/// The tile lists are the Dock's UI objects: all of this runs on the main queue.
static NSArray<NSArray *> *groups;                  // @[zone, isCopy, bundle, display, label, whether the zone's apps that are not running are hidden], as the app's file says
/// Per zone number, its lights: 1 in view, 2 focused (3 both). A zone not there has no band. As the app's lights file says.
static NSDictionary<NSNumber *, NSNumber *> *lights;
/// The focus colour the app wrote, for a dark and a light Dock: red, green, blue (three numbers each; nil: none).
static NSArray<NSNumber *> *accentDark, *accentLight;
/// How long the bands take to reach a new span: the scroll's glide while the layout glides, shorter as it follows.
static NSTimeInterval moveTime = 0.15;
/// Per zone, the part of it in view as fractions of its width (@[from, to]): the edges of a run move inside the group of its first and last zone.
static NSDictionary<NSNumber *, NSArray<NSNumber *> *> *lightSpans;
/// Per zone, its column: zones one above the other share one, and the part in view is a part of the column's groups together.
static NSDictionary<NSNumber *, NSNumber *> *lightColumns;
/// Whether the app's Settings window is open: the PaneFlip button keeps its hover then.
static BOOL settingsOpen;
/// Whether System Settings runs: its window is open (it quits with it), so the gear button keeps its hover then.
static BOOL systemSettingsOpen;
/// The layout editor's buttons while it is open (@[code, enabled, symbol, title], as DockEditorButtons.h reads them), and the display it is on: that display's bar shows them and nothing else. As the app's editor file says.
static NSArray<NSArray *> *editorButtons;
static NSString *editorDisplay;
@class PaneFlipLineFollower, PaneFlipToolbar;
/// The change between a bar's own items and the editor's: those that are there fade out, the bar takes its new width with nothing in it, the others fade in.
typedef NS_ENUM(int, PaneFlipTurn) { turnDone, turnHiding, turnSizing, turnShowing };
/// What is done to one bar.
@interface PaneFlipBarGroups : NSObject {
@public
    id bar;
    NSArray<NSArray *> *shown;                   // the groups' entries as they stand in the bar since the last arrangement (DockShownEntries.h)
    NSMutableDictionary<NSNumber *, id> *closed; // zone -> the tile under the button of its apps that are not running, kept for the bar's life as the spacers are
    BOOL tight;                                  // with all it would show the bar is wider than its display: the apps that are not running are hidden in every zone, but for those in `opened`
    NSMutableSet<NSNumber *> *opened;            // the zones that show them, too wide or not (DockFittingEntries)
    NSNumber *clicked;                           // the zone whose button was just clicked to show them, until the bar is arranged for it
    NSMutableDictionary<NSString *, id> *copies; // "zone bundle" -> the copy's tile
    NSMutableDictionary<NSString *, id> *made;   // bundle -> the tile made for an app of a zone that the bar has no tile of
    NSMutableDictionary<NSString *, id> *hidden; // bundle -> the tile taken out, its app being in other displays' zones only or hidden while it is not running
    NSMutableArray *spacers;                     // the spacer tiles added, in the order they stand
    NSMutableArray<NSString *> *numbers;         // per spacer, the number of the zone it heads; 0 for the one before the tiles without a zone
    NSMutableArray<NSNumber *> *zones;           // per spacer, the place of the zone it heads (as in the groups file); 0 for the one before the tiles without a zone
    NSHashTable *veiled;                         // the spacers whose line and number are not shown: an empty zone's while its room opens or closes
    NSMutableDictionary *tilesMade;              // "head zone" and "room zone" -> the spacer made for it, kept for the bar's life: the Dock still releases a spacer it was asked to remove
    NSMutableArray *rooms;                       // while an icon is dragged, the icon-wide place after each empty zone's head
    NSArray *original;                           // the tiles in the order the bar had them before the first arrangement
    PaneFlipLineFollower *follower;
    PaneFlipToolbar *toolbar;                    // the PaneFlip button over the bar's first tile
    PaneFlipToolbar *endbar;                     // the System Settings button over the bar's last tile
    NSMutableDictionary<NSNumber *, PaneFlipToolbar *> *closedButtons; // zone -> the button over its tile in `closed`, while that is in the bar
    BOOL editing;                                // the bar shows the layout editor's buttons: its own tiles stay in it, shrunk to nothing, so that the Dock's lists never change
    BOOL leaving;                                // the editor has closed: its tiles shrink while the bar's own grow again, and are taken out then
    PaneFlipTurn turn;                           // where the change between the bar's own items and the editor's is
    int turns;                                   // counts its steps: one that was overtaken does nothing when its time is up
    NSMutableDictionary<NSNumber *, id> *editorTiles;                    // code -> the tile under an editor button, while it is in the bar
    NSMutableDictionary<NSNumber *, PaneFlipToolbar *> *editorToolbars;  // code -> that button
    NSHashTable *allowed;                        // a second bar: the only tiles that may stand in it (read from its animation thread)
    int failures;                                // rounds that left the order not as wanted; the bar is left alone after a few until the file changes
}
@end
@implementation PaneFlipBarGroups
@end
/// What the button before the tiles without a zone tells the app, in place of a zone's place.
static const NSInteger allZones = -1;
/// What a click on the PaneFlip button at the bar's left end tells the app, in the same place as a zone's: it opens Settings.
static const NSInteger openSettingsButton = -2;
/// A click on the System Settings button at the bar's right end: the payload opens System Settings itself, so it is told to no app (the app's codes are -2 to -4 and -100 and under).
static const NSInteger systemSettingsButton = -5;
/// The button of a zone's apps that are not running tells the app this and the zone's place: they are hidden, or shown again (`DockZoneGroups.closedApps`).
static const NSInteger closedAppsButton = 100000;
static void drawLines(PaneFlipBarGroups *state);
static void nameToolbar(PaneFlipBarGroups *state);
static void nameTile(id tile, NSString *name);
static void showFloorLines(PaneFlipBarGroups *state);
static void drawToolbar(PaneFlipBarGroups *state);
static void removeToolbar(PaneFlipBarGroups *state);
static void removeLines(PaneFlipBarGroups *state);
static void watchPointer(void);
static void unwatchPointer(void);
static void pointerAt(CGEventType type, CGEventRef event);
static void syncToolbarHover(void);
static void unhoverClosed(PaneFlipBarGroups *state);
static void watchTileMenus(void);
static NSString *const fadeKey = @"paneflipFade", *const holdKey = @"paneflipHold";
static void hold(CALayer *layer);
static CALayer *layerOfTile(id tile);
static CALayer *rootOf(CALayer *layer);
static NSMutableArray<PaneFlipBarGroups *> *states;
static uintptr_t barAt, writeGateAt, outsideDragAt;
/// An icon is being dragged: the empty zones have their heads in the bars until it is let go.
static BOOL dragging;
/// The bar whose dummy tile the Dock inserted when this drag began.
static id dragSourceBar;
static id dockBar;
static id dockGlobals;
static BOOL checked;

static os_log_t groupsLog(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("PaneFlip", "dockPayload"); });
    return log;
}

static id send0(id object, const char *selector) { return ((id (*)(id, SEL))objc_msgSend)(object, sel_registerName(selector)); }

static BOOL takes(id object, const char *selector, unsigned arguments, const char *third) {
    NSMethodSignature *signature = [object methodSignatureForSelector:sel_registerName(selector)];
    return signature.numberOfArguments == arguments && (!third || strchr(third, *[signature getArgumentTypeAtIndex:3]));
}

/// The Dock's own DockBar, only when this is a Dock that is known and what the calls need is there with the argument types they are made with.
static id findDockBar(void) {
    if (checked) return dockBar;
    const struct mach_header_64 *header = (const struct mach_header_64 *)DockHeader();
    uintptr_t at = 0, globalsAt = 0;
    const struct load_command *command = (const struct load_command *)(header + 1);
    for (uint32_t i = 0; header && i < header->ncmds; i++, command = (const struct load_command *)((const char *)command + command->cmdsize)) {
        if (command->cmd != LC_UUID) continue;
        const uint8_t *u = ((const struct uuid_command *)command)->uuid;
        for (size_t k = 0; k < sizeof(knownDocks) / sizeof(*knownDocks); k++)
            if (!memcmp(u, knownDocks[k].uuid, 16)) { at = barAt = knownDocks[k].bar; writeGateAt = knownDocks[k].writeGate; globalsAt = knownDocks[k].globals; outsideDragAt = knownDocks[k].outsideDrag; }
        if (!at) os_log_info(groupsLog(), "groups: not a known Dock (%02X%02X%02X%02X...), left alone", u[0], u[1], u[2], u[3]);
    }
    Class barClass = objc_getClass("DockBar");
    if (!at) { checked = YES; return nil; }   // not a known Dock: final
    if (!barClass || !objc_getClass("DOCKSpacerTile") || !objc_getClass("DOCKFileTile")) return nil;   // not yet: looked for again
    id bar = (__bridge id)*(void **)(at + (uintptr_t)DockSlide());
    if (!bar) return nil;   // the Dock has not made its bar yet: looked for again (the payload may be in before it)
    checked = YES;
    if (object_getClass(bar) != barClass) {
        os_log_info(groupsLog(), "groups: the Dock's bar global does not hold a DockBar, left alone");
        return nil;
    }
    BOOL fits = [bar respondsToSelector:sel_registerName("tiles")]
        && takes(bar, "moveTileIdenticalTo:toIndex:forReason:", 5, "qQ") && takes(bar, "insertTile:atIndex:forReason:", 5, "qQ")
        && takes(bar, "removeTileAtIndex:forReason:", 4, nil)
        && [objc_getClass("DOCKSpacerTile") instancesRespondToSelector:sel_registerName("initWithDock:")]
        && [objc_getClass("DOCKFileTile") instancesRespondToSelector:sel_registerName("initWithDock:plist:isAppHint:GUID:isStatic:differentLocalization:anyStaticsEver:regionCodeChanged:systemHiddenChanged:")];
    if (!fits) {
        os_log_info(groupsLog(), "groups: the Dock's tile calls are not as expected, left alone (tiles %d, move %d, insert %d, remove %d)", [bar respondsToSelector:sel_registerName("tiles")],
                    takes(bar, "moveTileIdenticalTo:toIndex:forReason:", 5, "qQ"), takes(bar, "insertTile:atIndex:forReason:", 5, "qQ"), takes(bar, "removeTileAtIndex:forReason:", 4, nil));
        return nil;
    }
    id globals = globalsAt ? (__bridge id)*(void **)(globalsAt + (uintptr_t)DockSlide()) : nil;
    NSString *globalsClass = globals ? NSStringFromClass(object_getClass(globals)) : @"";
    if (([globalsClass hasPrefix:@"DockCore."] || [globalsClass isEqualToString:@"DockGlobals"]) && takes(globals, "darkDock", 2, nil)) dockGlobals = globals;
    os_log_info(groupsLog(), "groups: the Dock is known, its tiles are grouped (lines %d)", dockGlobals != nil);
    dockBar = bar;
    return bar;
}

static NSString *bundleOf(id tile) {
    return [tile respondsToSelector:sel_registerName("bundleIdentifier")] ? send0(tile, "bundleIdentifier") : nil;
}

static NSArray *tilesOf(id bar) { return send0(bar, "tiles"); }

/// With the pointer elsewhere a bar's animation thread may be asleep, and nothing in the bar moves.
static void wake(id bar) { ((void (*)(id, SEL))objc_msgSend)(send0(bar, "animationThread"), sel_registerName("wakeup")); }
static void showTile(id tile, BOOL shown);
static void tellActing(id tile, BOOL acting, pid_t pid);
/// The Dock's name labels seen so far; each names the tile in its `source`.
static NSHashTable *nameLabels;
/// A zone's button for its apps that are not running was clicked and the pointer has not moved since: no name is shown, neither the button's nor that of an icon that slides under the pointer.
static BOOL quiet;
static CGPoint quietAt;
static void setQuiet(BOOL on) {
    quiet = on;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (CALayer *label in nameLabels.allObjects) if (send0(label, "source")) label.hidden = on;
    [CATransaction commit];
}

/// A value of a tile that the Dock itself moves over time (its `DockFloatAnimatedProperty`; times in milliseconds of the Dock's clock).
typedef struct { void *isa; BOOL active; float from, now, to; long curve; double start, duration; } PaneFlipAnimated;
static PaneFlipAnimated *animatedOf(id tile, const char *name) {
    Ivar value = tile ? class_getInstanceVariable(object_getClass(tile), name) : NULL;
    return value && strstr(ivar_getTypeEncoding(value) ?: "", "DockFloatAnimatedProperty") ? (__bridge void *)object_getIvar(tile, value) : NULL;
}
static double millis(void) { return CACurrentMediaTime() * 1000; }
/// How long the Dock lets the icon of an app that starts grow, in milliseconds.
static const double growTime = 350;
/// Whether a tile has shrunk to nothing, or is on its way there.
static BOOL shrunk(id tile) { PaneFlipAnimated *scale = animatedOf(tile, "_scale"); return scale && scale->to == 0; }
static BOOL shrinking(id tile) { PaneFlipAnimated *scale = animatedOf(tile, "_scale"); return scale && scale->to == 0 && millis() < scale->start + scale->duration; }
/// Lets a tile grow and fade in, or shrink and fade out, as the Dock does it for an app that starts or ends: while a tile's scale moves the Dock lays the ones after it out from its width in
/// every frame, so none is over another. With no time it has its full size, or none, at once.
static void resize(id tile, BOOL whole, double time) {
    PaneFlipAnimated *scale = animatedOf(tile, "_scale"), *blend = animatedOf(tile, "_blend");
    Ivar update = class_getInstanceVariable(object_getClass(tile), "_needUpdate");
    if (!scale || !blend || !update) return;
    // A tile that is on its way out turns round where it is; the Dock starts a new one at a tenth.
    BOOL fresh = whole && !shrunk(tile);
    PaneFlipAnimated *values[2] = {scale, blend};
    for (int i = 0; i < 2; i++) {
        PaneFlipAnimated *value = values[i];
        value->active = NO;
        value->from = value->now = !time ? whole : fresh ? (i ? 0 : 0.1) : value->now;
        value->to = whole;
        value->start = millis();
        value->duration = time;
        // Last, for the animation thread.
        __atomic_store_n(&value->active, time > 0, __ATOMIC_RELEASE);
    }
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    layerOfTile(tile).opacity = blend->now;
    [CATransaction commit];
    *((uint8_t *)(__bridge void *)tile + ivar_getOffset(update)) |= 0x20;
}

static void removeTile(id bar, id tile) {
    NSUInteger at = [tilesOf(bar) indexOfObjectIdenticalTo:tile];
    if (at == NSNotFound) return;
    // The Dock does not take the name away with a tile removed under a resting pointer.
    for (id label in nameLabels.allObjects) {
        SEL detach = sel_registerName("detach");
        Method method = class_getInstanceMethod([label class], detach);
        if (method && !strcmp(method_getTypeEncoding(method), "v16@0:8") && send0(label, "source") == tile)
            ((void (*)(id, SEL))objc_msgSend)(label, detach);
    }
    ((void (*)(id, SEL, long long, id))objc_msgSend)(bar, sel_registerName("removeTileAtIndex:forReason:"), (long long)at, reason);
    showTile(tile, NO);
    if (shrunk(tile)) resize(tile, YES, 0);   // out of sight, so that it comes back whole
}

static id fileTile(id bar, id plist) {
    return ((id (*)(id, SEL, id, id, BOOL, id, BOOL, BOOL, BOOL, BOOL, BOOL))objc_msgSend)(((id (*)(Class, SEL))objc_msgSend)(objc_getClass("DOCKFileTile"), sel_registerName("alloc")),
        sel_registerName("initWithDock:plist:isAppHint:GUID:isStatic:differentLocalization:anyStaticsEver:regionCodeChanged:systemHiddenChanged:"), bar, plist, YES, nil, NO, NO, NO, NO, NO);
}

/// An app's name from its URL, without the ".app" that showing extensions puts there.
static NSString *appNameAtURL(NSURL *url) {
    NSString *name = url ? [NSFileManager.defaultManager displayNameAtPath:url.path] : nil;
    return [name.pathExtension isEqualToString:@"app"] ? name.stringByDeletingPathExtension : name;
}
/// The tile of an app, as if it were kept in the Dock; nil when the app is not installed.
static id fileTileForApp(PaneFlipBarGroups *state, NSString *bundle) {
    NSURL *url = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:bundle];
    if (!url) return nil;
    return fileTile(state->bar, @{@"bundle-identifier": bundle, @"file-label": appNameAtURL(url),
        @"file-data": @{@"_CFURLString": url.absoluteString, @"_CFURLStringType": @15}});
}
/// The tile of an app the bar has none of, as if it were kept in the Dock.
static id madeTile(PaneFlipBarGroups *state, NSString *bundle) {
    id tile = state->made[bundle];
    if (tile) return tile;
    tile = fileTileForApp(state, bundle);
    if (tile) state->made[bundle] = tile;
    return tile;
}
/// System Settings' tile for the menu of the bar's end button: kept apart from `made`, which every arrangement empties.
static id settingsAppTile(PaneFlipBarGroups *state) {
    id tile = state->tilesMade[@"settings app"];
    if (tile) return tile;
    tile = fileTileForApp(state, systemSettingsBundle);
    if (tile) state->tilesMade[@"settings app"] = tile;
    return tile;
}

/// A copy of the app's tile for the zone (made once, kept while the zone wants it).
static id copyTile(PaneFlipBarGroups *state, NSString *key, id original) {
    id bar = state->bar, copy = state->copies[key];
    if (copy || ![original respondsToSelector:sel_registerName("copyTilePlist")]) return copy;
    id plist = send0(original, "copyTilePlist");
    if (!plist) return nil;
    copy = fileTile(bar, plist);
    if (copy) state->copies[key] = copy;
    return copy;
}

static void showTile(id tile, BOOL shown);
/// A tile's `_squeeze`, what its width is in tiles (three floats at 0xc: now, from, to); NULL when the Dock has none of that kind.
static float *squeezeOf(id tile) {
    static Ivar squeeze;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        squeeze = class_getInstanceVariable(objc_getClass("Tile"), "_squeeze");
        if (squeeze && !strstr(ivar_getTypeEncoding(squeeze) ?: "", "DockFloatAnimatedProperty")) squeeze = NULL;
    });
    char *property = squeeze && tile ? (__bridge void *)object_getIvar(tile, squeeze) : NULL;
    return property ? (float *)(property + 0xc) : NULL;
}
static void setSqueeze(float *squeeze, float units) { squeeze[0] = squeeze[1] = squeeze[2] = units; }
/// How wide a head is, in tiles: room for the button with the same gaps as between a picture and the line. The Dock sets its small spacer to half a tile in every `update`, through the tile's `_squeeze` (three floats: now, from, to).
static const CGFloat headUnits = 0.86;
/// How wide the tile that every bar begins with is, in tiles: the room of the PaneFlip button, whose icon is as high as a zone button's symbol and half again as wide (the app icon's 24 by 16),
/// so its hover frame is wider than a zone's button (`headUnits` less 0.38): 0.48 + 0.68 * 0.48 / 2 for the icon (at most) + 0.22 for 0.11 of a tile (where an icon's picture starts) at each side. It is one tile,
/// so that it carries its own name, as a zone's head does.
static const CGFloat toolUnits = 0.86;
/// How wide the end button's tile is, in tiles: the PaneFlip button's room plus the 0.09 of a tile its line takes at each side, so line, button and glass edge stand as they do at the start.
static const CGFloat tailUnits = toolUnits + 0.18;
/// On the bar with the Trash the line stands about this far into the end button's tile: as far as the Dock's own separator is before the Trash (`place` takes it from there).
static const CGFloat trashLineUnits = 0.21;
static CGFloat tailUnitsOf(id bar) { return bar == dockBar ? tailUnits - 0.09 + trashLineUnits : tailUnits; }
static char headKey;
static char toolKey;
/// The tile at the end of every bar. The Dock takes a bar's width from where its last tile is on its way, so that tile has to be one that stays: without it a
/// head or room put in or taken out at the end makes the background shrink to the new tile's old place and grow from there.
static char unitsKey; // how wide the tile is, in tiles; also on the tiles in `closed`
static id tailOf(PaneFlipBarGroups *state) { return state->tilesMade[@"head -1"]; }
static BOOL isTailTile(PaneFlipBarGroups *state, id tile) { return tile && tailOf(state) == tile; }
/// The tile at the start of every bar that carries the PaneFlip button's name. The button stands over it.
static id toolOf(PaneFlipBarGroups *state) { return state->tilesMade[@"head -2"]; }
static BOOL isToolTile(PaneFlipBarGroups *state, id tile) { return tile && toolOf(state) == tile; }
static void (*oldSpacerUpdate)(id, SEL);
static void spacerUpdate(id self, SEL _cmd) {
    static IMP tileUpdate;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ tileUpdate = class_getMethodImplementation(objc_getClass("Tile"), _cmd); });
    float *squeeze = objc_getAssociatedObject(self, &headKey) ? squeezeOf(self) : NULL;
    if (!squeeze) return oldSpacerUpdate(self, _cmd);
    NSNumber *units = objc_getAssociatedObject(self, &unitsKey);
    setSqueeze(squeeze, units ? units.doubleValue : objc_getAssociatedObject(self, &toolKey) ? toolUnits : headUnits);
    // Past the spacer's own update, which would set the half.
    ((void (*)(id, SEL))tileUpdate)(self, _cmd);
}

/// Sets one of the Dock's own yes-or-no marks of a tile. The two set here are each the seventh of the bit fields that share their byte.
/// `_canBeDragged`: off for a tile that stays where it is, as for the Dock's own undraggable ones. `_updateDirect`: on, the next layout puts the tile at its place at once and does not move it there.
static void setMark(id tile, const char *name, BOOL on) {
    Ivar mark = class_getInstanceVariable(object_getClass(tile), name);
    if (!mark) return;
    uint8_t *byte = (uint8_t *)(__bridge void *)tile + ivar_getOffset(mark);
    *byte = on ? *byte | 0x40 : *byte & ~0x40;
}
/// Set on a room that has given width away.
static char narrowKey;
/// A zone's spacer: the small one at its head (0: before the tiles without a zone), or the one as wide as an icon where an icon can be let go in while the zone is empty.
static id spacerFor(PaneFlipBarGroups *state, NSNumber *zone, BOOL room) {
    NSString *key = [NSString stringWithFormat:@"%@ %@", room ? @"room" : @"head", zone];
    id spacer = state->tilesMade[key];
    if (spacer) {
        // A room stood narrow when it was last taken out: it comes back whole.
        float *squeeze = objc_getAssociatedObject(spacer, &narrowKey) ? squeezeOf(spacer) : NULL;
        if (squeeze) { setSqueeze(squeeze, 1); objc_setAssociatedObject(spacer, &narrowKey, nil, OBJC_ASSOCIATION_RETAIN); }
        showTile(spacer, YES);
        return spacer;
    }
    spacer = ((id (*)(id, SEL, id))objc_msgSend)(((id (*)(Class, SEL))objc_msgSend)(objc_getClass("DOCKSpacerTile"), sel_registerName("alloc")), sel_registerName("initWithDock:"), state->bar);
    if (!spacer) return nil;
    // A zone's line and number stay where they are.
    setMark(spacer, "_canBeDragged", NO);
    if (!room) {
        if (!oldSpacerUpdate) {
            Method method = class_getInstanceMethod(objc_getClass("DOCKSpacerTile"), sel_registerName("update"));
            if (method && !strcmp(method_getTypeEncoding(method), "v16@0:8")) oldSpacerUpdate = (void *)method_setImplementation(method, (IMP)spacerUpdate);
        }
        if (oldSpacerUpdate) objc_setAssociatedObject(spacer, &headKey, @YES, OBJC_ASSOCIATION_RETAIN);
    }
    // Type 1 is the Dock's small spacer (half a tile), type 0 the one as wide as an icon; the Dock's own separator tile makes it add spacers of its own.
    Ivar type = class_getInstanceVariable(object_getClass(spacer), "_type");
    if (type && !room) *(long *)((char *)(__bridge void *)spacer + ivar_getOffset(type)) = 1;
    return state->tilesMade[key] = spacer;
}

/// A tile taken out of a bar's list keeps its layers in the bar's window (the Dock only takes them out when it deletes the tile): they are hidden with it.
static void showTile(id tile, BOOL shown) {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (Class c = object_getClass(tile); c; c = class_getSuperclass(c)) {
        unsigned n = 0;
        Ivar *ivars = class_copyIvarList(c, &n);
        for (unsigned i = 0; i < n; i++) {
            const char *type = ivar_getTypeEncoding(ivars[i]);
            if (!type || type[0] != '@' || !strstr(type, "Layer")) continue;
            id layer = object_getIvar(tile, ivars[i]);
            if ([layer isKindOfClass:[CALayer class]]) [layer setHidden:!shown];
        }
        free(ivars);
    }
    [CATransaction commit];
}

static NSString *displayOf(id bar) {
    CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID([[bar valueForKeyPath:@"display.identifier"] unsignedIntValue]);
    if (!uuid) return nil;
    NSString *text = CFBridgingRelease(CFUUIDCreateString(NULL, uuid));
    CFRelease(uuid);
    return text;
}

/// How long the edge is that a bar stands at, as the Dock compares it with the bar: the width of its display, or for a Dock at a side the height under the menu bar. A display that is gone has none.
static CGFloat roomOf(id bar) {
    CGSize display = CGDisplayBounds([[bar valueForKeyPath:@"display.identifier"] unsignedIntValue]).size;
    if (!((long (*)(id, SEL))objc_msgSend)(bar, sel_registerName("barOrientation"))) return display.width;
    return MIN(display.height, [[bar valueForKeyPath:@"display.stageHeight"] doubleValue]);
}
static char spareKey; // on a bar, how many icons of apps that are not running stand in it: they go when it gets too wide (`barWidth`)
static void setSpare(id bar, NSUInteger icons) { objc_setAssociatedObject(bar, &spareKey, @(icons), OBJC_ASSOCIATION_RETAIN); }

static BOOL isKind(id tile, NSString *name) { return [NSStringFromClass([tile class]) isEqualToString:name]; }
/// Where the Trash stands among a bar's tiles (NSNotFound: none).
static NSUInteger trashIndexOf(NSArray *tiles) {
    for (NSUInteger i = 0; i < tiles.count; i++) if (isKind(tiles[i], @"DOCKTrashTile")) return i;
    return NSNotFound;
}
static BOOL flag(id tile, const char *selector) {
    SEL sel = sel_registerName(selector);
    return [tile respondsToSelector:sel] && ((BOOL (*)(id, SEL))objc_msgSend)(tile, sel);
}
static NSArray<NSString *> *userKept;         // PaneFlip's list less the apps it holds for a zone; read at each arrangement
/// A kept tile with no reason to stand: not running, not recent, not one the user keeps (it has a zone elsewhere, or had one).
static BOOL keptOnly(id tile) {
    return isKind(tile, @"DOCKFileTile") && !flag(tile, "actingAsProcess") && !flag(tile, "isRecent") && ![userKept containsObject:bundleOf(tile)];
}
/// Whether an app's icon may stand where it would: System Settings' only when a zone has it or the user keeps it (its button opens its window).
static BOOL systemSettingsAllowed(NSString *bundle, BOOL inZone) {
    return ![bundle isEqualToString:systemSettingsBundle] || inZone || [userKept containsObject:bundle];
}
/// The apps whose start the Dock was told of in the last moments, once for each bar: the system may not list them yet.
static NSCountedSet<NSString *> *starting;
/// Finder's process always runs: the app says when Finder has no window open. Its icon has no dot then, and in a zone it counts as not running.
static BOOL hideFinderDot;
/// Whether an app runs as the Dock counts it. One that macOS has put in the background does not (it does so with some apps once their last window is closed), though its process goes on.
static BOOL runs(NSString *bundle) {
    if ([starting containsObject:bundle]) return YES;
    if (hideFinderDot && [bundle isEqualToString:@"com.apple.finder"]) return NO;
    for (NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:bundle])
        if (app.activationPolicy == NSApplicationActivationPolicyRegular) return YES;
    return NO;
}

/// Whether an app is hidden in a zone, as it is not running.
static BOOL hiddenIn(NSArray<NSArray *> *shown, NSString *bundle) {
    for (NSArray *entry in shown) if (entry.count > 6 && [entry[5] boolValue] && [entry[6] containsObject:bundle]) return YES;
    return NO;
}
/// The same for one of its zones.
static BOOL hiddenAt(NSArray<NSArray *> *shown, NSNumber *zone, NSString *bundle) {
    for (NSArray *entry in shown) if (entry.count > 6 && [entry[0] isEqual:zone]) return [entry[5] boolValue] && [entry[6] containsObject:bundle];
    return NO;
}
static void arrangeNow(void);
static void layOut(id bar, NSArray *before);
/// How wide the button of a zone's apps that are not running is, in tiles.
static const CGFloat closedUnits = 0.7;
/// The tile under a zone's button for these apps of it, which are not running; nil when none of them is installed.
static id closedTile(PaneFlipBarGroups *state, NSNumber *zone, NSArray<NSString *> *bundles) {
    BOOL installed = NO;
    for (NSString *bundle in bundles) if ([NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:bundle]) { installed = YES; break; }
    id tile = installed ? spacerFor(state, @(closedAppsButton + zone.integerValue), NO) : nil;
    if (!tile) return nil;
    objc_setAssociatedObject(tile, &unitsKey, @(closedUnits), OBJC_ASSOCIATION_RETAIN);
    // The Dock would move a tile that is new in the bar to its zone from an end of the bar.
    if ([tilesOf(state->bar) indexOfObjectIdenticalTo:tile] == NSNotFound) setMark(tile, "_updateDirect", YES);
    return state->closed[zone] = tile;
}

/// How wide a bar is with these entries, in tiles. `extras`: the tiles of ours in `current`; `originals`: the tiles there are for the apps.
static CGFloat unitsOf(PaneFlipBarGroups *state, NSArray<NSArray *> *entries, NSArray *current, NSHashTable *extras, NSDictionary<NSString *, id> *originals) {
    CGFloat units = toolUnits + tailUnitsOf(state->bar);
    NSNumber *zone = nil;
    for (NSArray *entry in entries) {
        if (![entry[0] isEqual:zone]) units += headUnits;
        zone = entry[0];
        NSString *bundle = entry[2];
        if (entry.count > 6) units += closedUnits;
        else if (![bundle isEqualToString:@"-"] && (originals[bundle] || [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:bundle])) units += 1;
    }
    if (state->bar != dockBar) return units;
    NSMutableSet<NSString *> *zoned = [NSMutableSet set], *here = [NSMutableSet set];
    for (NSArray *entry in groups) [zoned addObject:entry[2]];
    for (NSArray *entry in entries) [here addObject:entry[2]];
    if (![here containsObject:@"com.apple.finder"] && !hiddenIn(entries, @"com.apple.finder")) [zoned removeObject:@"com.apple.finder"];
    if (entries.count) units += headUnits;
    for (id tile in current) {
        NSString *bundle = bundleOf(tile);
        if ([extras containsObject:tile] || (bundle && ([zoned containsObject:bundle] || keptOnly(tile) || !systemSettingsAllowed(bundle, NO)))) continue;
        float *squeeze = squeezeOf(tile);
        units += squeeze ? squeeze[0] : 1;
    }
    // Those `wantedOrder` puts in beside them: an app that comes back from other displays' zones without one, and an app the user keeps that the bar came without.
    for (NSString *bundle in state->hidden)
        if (![zoned containsObject:bundle] && !keptOnly(state->hidden[bundle]) && systemSettingsAllowed(bundle, NO) && (runs(bundle) || !isKind(state->hidden[bundle], @"DOCKProcessTile"))) units += 1;
    for (NSString *bundle in userKept) if (!originals[bundle] && [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:bundle]) units += 1;
    return units;
}

/// The tiles in the order the groups want them, or nil when that cannot be made.
static NSArray *wantedOrder(PaneFlipBarGroups *state, NSArray *current) {
    id bar = state->bar;
    for (id room in state->rooms) removeTile(bar, room);
    if (state->rooms.count) current = [tilesOf(bar) copy];
    @synchronized (state) { [state->rooms removeAllObjects]; }
    NSArray<NSArray *> *before = state->shown;
    NSMutableArray *wanted = [NSMutableArray array];
    // The bar's first tile, with or without zones: the PaneFlip button's name.
    id tool = spacerFor(state, @-2, NO);
    if (!tool) return nil;
    objc_setAssociatedObject(tool, &toolKey, @YES, OBJC_ASSOCIATION_RETAIN);
    [wanted addObject:tool];
    NSMutableDictionary<NSString *, id> *originals = [state->hidden mutableCopy];
    NSHashTable *extras = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (id extra in state->copies.allValues) [extras addObject:extra];
    for (id extra in state->spacers) [extras addObject:extra];
    for (id extra in state->made.allValues) [extras addObject:extra];
    for (id extra in state->closed.allValues) [extras addObject:extra];
    if (tailOf(state)) [extras addObject:tailOf(state)];
    [extras addObject:tool];
    for (id tile in current) {
        NSString *bundle = bundleOf(tile);
        if (!bundle || [extras containsObject:tile]) continue;
        originals[bundle] = tile;
        DockParkedTileStanding(state->hidden, bundle, tile);
    }
    NSString *display = displayOf(bar);
    CGFloat size = [[bar valueForKey:@"desiredTileSize"] floatValue], room = roomOf(bar);
    BOOL (^running)(NSString *) = ^BOOL(NSString *bundle) { return runs(bundle); };
    NSArray<NSArray *> *mine = DockFittingEntries(groups, display, state->opened, &state->clicked, &state->tight, running,
                                                  ^BOOL(NSArray *entries) { return DockTooWide(unitsOf(state, entries, current, extras, originals), size, room); });
    state->shown = mine;
    // The icons that a zone hides shrink first, and go with the arrangement after that. An app that starts does not wait: its icon has to stand before the Dock looks for it.
    double time = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? 0 : growTime;
    if (time && !starting.count) {
        BOOL leaves = NO, waits = NO;
        for (NSArray *entry in before) {
            NSString *bundle = entry[2];
            id tile = !hiddenAt(mine, entry[0], bundle) ? nil : [entry[1] boolValue] ? state->copies[[NSString stringWithFormat:@"%@ %@", entry[0], bundle]] : originals[bundle] ?: state->made[bundle];
            if (!tile || [current indexOfObjectIdenticalTo:tile] == NSNotFound) continue;
            resize(tile, NO, time);
            leaves = YES;
        }
        if (leaves) {
            layOut(bar, nil);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(time * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{ arrangeNow(); });
        }
        for (id tile in current) if (shrinking(tile) && hiddenIn(mine, bundleOf(tile))) waits = YES;
        if (waits) {
            state->shown = DockEntriesBetween(before, mine, groups, display, running);
            return nil;
        }
    }
    // The zones' apps with a tile in this bar, and those without one: of other displays' zones only, or hidden while they are not running.
    NSMutableSet<NSString *> *here = [NSMutableSet set], *foreign = [NSMutableSet set];
    for (NSArray *entry in mine) [here addObject:entry[2]];
    for (NSArray *entry in groups) [foreign addObject:entry[2]];
    [foreign minusSet:here];
    // System Settings' icon is not wanted beside its button: it is kept out as an app of another display's zone is, unless a zone has it or the user keeps it.
    if (!systemSettingsAllowed(systemSettingsBundle, [here containsObject:systemSettingsBundle])) [foreign addObject:systemSettingsBundle];
    NSMutableArray *spacers = [NSMutableArray array];
    NSMutableArray<NSString *> *numbers = [NSMutableArray array];
    NSMutableArray<NSNumber *> *zones = [NSMutableArray array];
    // A tile of ours that was dragged out of the bar is gone with it: another is made.
    for (NSMutableDictionary *ours in @[state->copies, state->made])
        for (NSString *key in ours.allKeys)
            if ([current indexOfObjectIdenticalTo:ours[key]] == NSNotFound) [ours removeObjectForKey:key];
    NSMutableSet<NSString *> *keep = [NSMutableSet set], *keepMade = [NSMutableSet set];
    NSInteger zone = 0;
    NSUInteger spare = 0;
    for (NSArray *entry in mine) {
        NSString *bundle = entry[2], *key = [NSString stringWithFormat:@"%@ %@", entry[0], bundle];
        id tile = nil;   // an empty zone: its head only (no room, which a drag brings), always, so that no scroll changes the tiles
        if (entry.count > 6) {
            tile = closedTile(state, entry[0], entry[6]);
            if (![entry[5] boolValue]) spare += [entry[6] count];
            // The button of a zone whose first app ends comes where that one's icon has shrunk, and makes its room as an icon does.
            if (tile && before && [entry[5] boolValue] && [current indexOfObjectIdenticalTo:tile] == NSNotFound) resize(tile, YES, time);
        }
        else if (![bundle isEqualToString:@"-"]) {
            id original = originals[bundle];
            if (!original && (original = madeTile(state, bundle))) [keepMade addObject:bundle];
            if (!original) continue;
            tile = [entry[1] boolValue] ? copyTile(state, key, original) : original;
            if (!tile || [wanted indexOfObjectIdenticalTo:tile] != NSNotFound) continue;
        }
        if ([entry[0] integerValue] != zone) {
            id spacer = spacerFor(state, entry[0], NO);
            if (!spacer) return nil;
            [wanted addObject:spacer];
            [spacers addObject:spacer];
            [numbers addObject:entry[4]];
            [zones addObject:entry[0]];
        }
        zone = [entry[0] integerValue];
        if (!tile) continue;
        [wanted addObject:tile];
        // The app has started or is shown again: the Dock would move its icon to the zone from where the tile last stood, a new one from an end of the bar.
        BOOL started = hiddenIn(before, bundle);
        if (started || shrunk(tile)) setMark(tile, "_updateDirect", YES);
        // Shown again or started, it grows (the Dock makes it jump meanwhile, as one that is new to it).
        if (hiddenAt(before, entry[0], bundle)) {
            BOOL turns = shrunk(tile), button = NO;
            for (NSArray *other in mine) if (other.count > 6 && [other[0] isEqual:entry[0]]) button = YES;
            resize(tile, YES, time);
            // The last one takes the place of the zone's button: from its width on, so that nothing beside it jumps.
            PaneFlipAnimated *scale = animatedOf(tile, "_scale");
            if (time && !button && !turns && scale) scale->from = scale->now = closedUnits;
        } else if (shrunk(tile)) resize(tile, YES, 0);
        id parked = DockParkedTileTaken(state->hidden, bundle, tile);
        if (parked) showTile(parked, YES);
        // A tile parked since the app last ran may act as a process that is gone: markRunning tells a second bar's the new one, the Dock its own bar's as the app starts.
        if (parked && (bar != dockBar || started) && isKind(parked, @"DOCKFileTile")) tellActing(parked, NO, 0);
        if ([entry[1] boolValue]) [keep addObject:key];
    }
    if (bar != dockBar) {
        // A second bar has its display's groups and nothing else: no app without a zone, no Trash, no separator.
        for (id tile in current) {
            if ([wanted indexOfObjectIdenticalTo:tile] != NSNotFound || [extras containsObject:tile]) continue;
            NSString *bundle = bundleOf(tile);
            if (bundle && ![here containsObject:bundle] && !(bar != dockBar && isKind(tile, @"DOCKProcessTile"))) state->hidden[bundle] = tile;
            removeTile(bar, tile);
        }
    } else if (wanted.count > 1) {   // the other tiles after the groups, as they stand (more than the button's room)
        id spacer = spacerFor(state, @0, NO);
        if (!spacer) return nil;
        [wanted addObject:spacer];
        [spacers addObject:spacer];
        [numbers addObject:@"0"];
        [zones addObject:@0];
    }
    if (bar == dockBar) {
    // Finder's tile stays in the Dock's own bar, also when only other displays' zones have it, unless it is hidden in a zone here.
    if (!hiddenIn(mine, @"com.apple.finder")) [foreign removeObject:@"com.apple.finder"];
    // An app without a zone that PaneFlip's list keeps and the bar has no tile of (kept in an earlier Dock).
    for (NSString *bundle in userKept) {
        if ([foreign containsObject:bundle] || [here containsObject:bundle] || (originals[bundle] && !state->hidden[bundle])) continue;
        id tile = madeTile(state, bundle);
        if (tile) { [wanted addObject:tile]; [keepMade addObject:bundle]; [state->hidden removeObjectForKey:bundle]; }
    }
    // The tile of an app that was only running is nothing once the app has quit.
    for (NSString *bundle in state->hidden.allKeys)
        if ([NSStringFromClass([state->hidden[bundle] class]) isEqualToString:@"DOCKProcessTile"] && !runs(bundle)) [state->hidden removeObjectForKey:bundle];
    // A tile that comes back without a zone stands first among the others (after the Trash it would be lost).
    for (NSString *bundle in state->hidden.allKeys)
        if (![foreign containsObject:bundle] && !keptOnly(state->hidden[bundle])) { showTile(state->hidden[bundle], YES); [wanted addObject:state->hidden[bundle]]; [state->hidden removeObjectForKey:bundle]; }
    for (id tile in current) {
        if ([wanted indexOfObjectIdenticalTo:tile] != NSNotFound || [extras containsObject:tile]) continue;
        NSString *bundle = bundleOf(tile);
        if (bundle && ([foreign containsObject:bundle] || keptOnly(tile))) {
            state->hidden[bundle] = tile;
            removeTile(bar, tile);
        } else [wanted addObject:tile];
    }
    }
    // The System Settings button's room is the last thing in every bar, after the Trash too.
    id tail = spacerFor(state, @-1, NO);
    if (!tail) return nil;
    objc_setAssociatedObject(tail, &unitsKey, @(tailUnitsOf(bar)), OBJC_ASSOCIATION_RETAIN);
    [wanted addObject:tail];
    // With Reduce Motion nothing slides: the other tiles are at their new places at once too.
    if (!time && ![before isEqual:mine]) for (id tile in wanted) setMark(tile, "_updateDirect", YES);
    // What is not wanted any more goes: copies of zones that dropped the app, spacers beyond the ones used, the buttons of zones whose apps all run.
    for (NSString *key in state->copies.allKeys)
        if (![keep containsObject:key]) { removeTile(bar, state->copies[key]); [state->copies removeObjectForKey:key]; }
    // A made tile goes when its app has another tile or has left the zones; one whose app runs is the Dock's by now and stays.
    for (NSString *bundle in state->made.allKeys)
        if (![keepMade containsObject:bundle]) {
            if (originals[bundle] || !runs(bundle)) removeTile(bar, state->made[bundle]);
            [state->made removeObjectForKey:bundle];
        }
    for (id spacer in state->spacers) if ([spacers indexOfObjectIdenticalTo:spacer] == NSNotFound) removeTile(bar, spacer);
    for (id tile in state->closed.allValues) if ([wanted indexOfObjectIdenticalTo:tile] == NSNotFound) removeTile(bar, tile);
    @synchronized (state) { [state->spacers setArray:spacers]; }
    [state->numbers setArray:numbers];
    [state->zones setArray:zones];
    setSpare(bar, spare);
    return wanted;
}

/// The Dock draws its tiles from its animation thread, which sleeps until something wakes it (the pointer over the Dock did): the call the Dock makes when it comes back from
/// hidden lays the tiles out afresh. Made only when the order changed.
static void layOut(id bar, NSArray *before) {
    SEL sel = sel_registerName("modeChangedFromHiddenToNormal");
    if ([before isEqualToArray:tilesOf(bar)] || ![bar respondsToSelector:sel] || [bar methodSignatureForSelector:sel].numberOfArguments != 2) return;
    ((void (*)(id, SEL))objc_msgSend)(bar, sel);
    // A second bar's animation thread is not woken by that call.
    if (bar != dockBar)
    wake(bar);
    // The rects the mouse events come from follow the tiles, once they have settled.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ DockBarsAim(YES); });
}

static void takeBackExtras(PaneFlipBarGroups *state) {
    removeLines(state);
    removeToolbar(state);
    for (id tile in state->copies.allValues) removeTile(state->bar, tile);
    for (id tile in state->closed.allValues) removeTile(state->bar, tile);
    state->shown = nil;
    for (id tile in [state->spacers arrayByAddingObjectsFromArray:state->rooms]) removeTile(state->bar, tile);
    if (tailOf(state)) removeTile(state->bar, tailOf(state));
    id tool = toolOf(state);
    if (tool) removeTile(state->bar, tool);
    @synchronized (state) { [state->rooms removeAllObjects]; }
    for (NSString *bundle in state->made)
        if (!runs(bundle)) removeTile(state->bar, state->made[bundle]);
    [state->made removeAllObjects];
    [state->copies removeAllObjects];
    @synchronized (state) { [state->spacers removeAllObjects]; }
}

static BOOL standsAs(id bar, NSArray *wanted) {
    NSArray *live = tilesOf(bar);
    if (live.count < wanted.count) return NO;
    for (NSUInteger i = 0; i < wanted.count; i++) if (live[i] != wanted[i]) return NO;
    return YES;
}

/// Each tile goes to its place from the front, so a move is always toward the front.
static void placeTiles(id bar, NSArray *wanted) {
    for (NSUInteger i = 0; i < wanted.count; i++) {
        NSArray *live = tilesOf(bar);
        if (i < live.count && live[i] == wanted[i]) continue;
        NSUInteger from = [live indexOfObjectIdenticalTo:wanted[i]];
        if (from == NSNotFound) showTile(wanted[i], YES);
        if (from == NSNotFound) ((void (*)(id, SEL, id, long long, id))objc_msgSend)(bar, sel_registerName("insertTile:atIndex:forReason:"), wanted[i], (long long)i, reason);
        else ((void (*)(id, SEL, id, long long, id))objc_msgSend)(bar, sel_registerName("moveTileIdenticalTo:toIndex:forReason:"), wanted[i], (long long)i, reason);
    }
}

/// Finder's icon is dragged like the others while the groups stand: the Dock's bar saves into PaneFlip's list only, so a moved Finder never reaches the user's.
static void freeFinder(PaneFlipBarGroups *state, BOOL on) {
    // Also while it is taken out: it can come back in this arrangement, or with the Dock's own order.
    for (id tile in [tilesOf(state->bar) arrayByAddingObjectsFromArray:state->hidden.allValues])
        if ([NSStringFromClass([tile class]) isEqualToString:@"DOCKDesktopTile"]) DockFinderDrag(tile, on);
}

static PaneFlipBarGroups *stateOf(id bar);
/// Whether a tile's running dot is out of sight: Finder's with no window open, and every one in a bar that shows the layout editor's buttons (a dot does not shrink with its tile).
static BOOL dotOut(id tile) {
    PaneFlipBarGroups *state = stateOf(send0(tile, "dock"));
    return (hideFinderDot && [bundleOf(tile) isEqualToString:@"com.apple.finder"]) || (state && (state->editing || state->leaving));
}
static float (*oldDotOpacity)(id, SEL);
static float dotOpacity(id self, SEL _cmd) {
    if (dotOut(self)) return 0;
    return oldDotOpacity(self, _cmd);
}
/// A drag takes the icon's dot away altogether and the Dock does not always give it back: a Finder that runs gets it again.
static void giveFinderDot(id bar) {
    if (hideFinderDot || ![NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.finder"].count) return;
    for (id tile in [tilesOf(bar) copy])
        if ([bundleOf(tile) isEqualToString:@"com.apple.finder"] && [tile respondsToSelector:sel_registerName("addIndicator")]) ((void (*)(id, SEL))objc_msgSend)(tile, sel_registerName("addIndicator"));
}
/// macOS 26's Dock has no opacity to ask for: the dot's layer itself stays out of sight, also one made later. The Dock shows its dots again each time it lays
/// the bar out.
static void (*oldAddDot)(id, SEL);
static void (*oldDotHidden)(id, SEL, BOOL);
static const char dotHeld;
static void dotHidden(id self, SEL _cmd, BOOL hidden) { oldDotHidden(self, _cmd, hidden || objc_getAssociatedObject(self, &dotHeld)); }
static CALayer *dotOf(id tile) {
    Ivar ivar = class_getInstanceVariable(object_getClass(tile), "_indicatorLayer");
    return ivar ? object_getIvar(tile, ivar) : nil;
}
static void hideDot(id tile) {
    CALayer *dot = dotOf(tile);
    if (!dot) return;
    BOOL out = dotOut(tile);
    objc_setAssociatedObject(dot, &dotHeld, out ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dot.hidden = out;
}
static void addDot(id self, SEL _cmd) {
    oldAddDot(self, _cmd);
    if (dotOut(self)) hideDot(self);
}
/// Has the Dock ask again whether the tile's dot is in sight (`dotOut`).
static void lookAtDot(id tile) {
    SEL blend = sel_registerName("updateIndicatorBlendTarget");
    if (![objc_getClass("Tile") instancesRespondToSelector:sel_registerName("targetIndicatorOpacity")]) hideDot(tile);
    else if ([tile respondsToSelector:blend]) ((void (*)(id, SEL))objc_msgSend)(tile, blend);
}
static void setFinderDotHidden(BOOL hide) {
    id own = findDockBar();
    if (!own) return;
    BOOL asks = [objc_getClass("Tile") instancesRespondToSelector:sel_registerName("targetIndicatorOpacity")];
    if (!asks && !oldAddDot) {
        Method method = class_getInstanceMethod(objc_getClass("Tile"), sel_registerName("addIndicator"));
        Class dots = objc_getClass("DOCKIndicatorLayer");
        Method hidden = class_getInstanceMethod(dots, @selector(setHidden:));
        if (!method || !hidden) return;
        oldDotHidden = (void *)method_getImplementation(hidden);
        class_replaceMethod(dots, @selector(setHidden:), (IMP)dotHidden, method_getTypeEncoding(hidden));
        oldAddDot = (void *)method_getImplementation(method);
        method_setImplementation(method, (IMP)addDot);
    }
    if (asks && !oldDotOpacity) {
        Method method = class_getInstanceMethod(objc_getClass("Tile"), sel_registerName("targetIndicatorOpacity"));
        if (!method || strcmp(method_getTypeEncoding(method), "f16@0:8")) return;
        oldDotOpacity = (void *)method_setImplementation(method, (IMP)dotOpacity);
    }
    hideFinderDot = hide;
    // The dot's fade starts at the Dock's frame clock, which stands still while the Dock is idle: from there it would be over before its first frame.
    SEL clock = sel_registerName("setMainMillis:");
    if ([dockGlobals respondsToSelector:clock]) ((void (*)(id, SEL, double))objc_msgSend)(dockGlobals, clock, CACurrentMediaTime() * 1000);
    NSMutableArray *bars = [NSMutableArray arrayWithObject:own];
    for (PaneFlipBarGroups *state in states) if (state->bar != own) [bars addObject:state->bar];
    for (id bar in bars) {
        giveFinderDot(bar);
        PaneFlipBarGroups *state = stateOf(bar);
        for (id tile in state ? [tilesOf(bar) arrayByAddingObjectsFromArray:state->hidden.allValues] : [tilesOf(bar) copy])
            if ([bundleOf(tile) isEqualToString:@"com.apple.finder"]) lookAtDot(tile);
        wake(bar);
    }
}

static void endEditor(PaneFlipBarGroups *state);
static NSArray<CALayer *> *itemLayers(PaneFlipBarGroups *state);
/// The bar's tiles as they were before the first arrangement, the ones taken out included.
static void putBack(PaneFlipBarGroups *state) {
    id bar = state->bar;
    NSArray *before = [tilesOf(bar) copy];
    freeFinder(state, NO);
    state->turns++;
    state->turn = turnDone;
    for (CALayer *layer in itemLayers(state)) { [layer removeAnimationForKey:fadeKey]; [layer removeAnimationForKey:holdKey]; }
    endEditor(state);
    takeBackExtras(state);
    if (!state->original) return;
    NSMutableArray *wanted = [NSMutableArray array];
    NSArray *live = tilesOf(bar), *out = state->hidden.allValues;
    for (id tile in state->original) if ([live indexOfObjectIdenticalTo:tile] != NSNotFound || [out indexOfObjectIdenticalTo:tile] != NSNotFound) [wanted addObject:tile];
    for (id tile in live) if ([wanted indexOfObjectIdenticalTo:tile] == NSNotFound) [wanted addObject:tile];
    for (id tile in out) showTile(tile, YES);
    for (id tile in wanted) if (shrunk(tile)) resize(tile, YES, 0);
    placeTiles(bar, wanted);
    [state->hidden removeAllObjects];
    layOut(bar, before);
    state->original = nil;
}

/// The serial number of a running app's process, which a tile that acts as it is told: NO when it cannot be read.
static BOOL serialOfProcess(pid_t pid, uint64_t *serial) {
    static OSStatus (*serialOf)(pid_t, uint64_t *);
    if (!serialOf) serialOf = dlsym(RTLD_DEFAULT, "GetProcessForPID");
    return serialOf && !serialOf(pid, serial);
}
/// Lets the tile act as its app's running process (its running dot), or stops it acting: the only calls markRunning and the end button's menu share.
static void tellActing(id tile, BOOL acting, pid_t pid) {
    SEL act = sel_registerName("actAsProcess:"), stop = sel_registerName("stopActingAsProcess");
    if (![tile respondsToSelector:act] || ![tile respondsToSelector:stop]) return;
    if (!acting) { ((void (*)(id, SEL))objc_msgSend)(tile, stop); return; }
    uint64_t serial = 0;
    if (serialOfProcess(pid, &serial)) ((void (*)(id, SEL, uint64_t))objc_msgSend)(tile, act, serial);
}
static const char toldKey; // on a tile, the process it was told to act as: an app that ends and starts again between two arrangements has another
/// The Dock keeps the running dots of its own bar only, and there one for each app: those of the copies in it and of a second bar's tiles are set from what runs,
/// at every arrangement (an app's start and end bring one). A tile has its dot while it acts as the app's process, which is told with the process's serial number.
static void markRunning(id bar) {
    BOOL own = bar == dockBar;
    NSMutableDictionary<NSString *, NSNumber *> *running = [NSMutableDictionary dictionary];
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications)
        if (app.bundleIdentifier && app.activationPolicy == NSApplicationActivationPolicyRegular) running[app.bundleIdentifier] = @(app.processIdentifier);
    SEL act = sel_registerName("actAsProcess:"), stop = sel_registerName("stopActingAsProcess");
    BOOL changed = NO;
    for (id tile in own ? stateOf(bar)->copies.allValues : tilesOf(bar)) {
        NSString *bundle = bundleOf(tile);
        if (!bundle || ![NSStringFromClass([tile class]) isEqualToString:@"DOCKFileTile"] || ![tile respondsToSelector:act] || ![tile respondsToSelector:stop]) continue;
        BOOL acting = ((BOOL (*)(id, SEL))objc_msgSend)(tile, sel_registerName("actingAsProcess"));
        if (running[bundle]) {
            CALayer *dot = dotOf(tile);
            NSNumber *told = objc_getAssociatedObject(tile, &toldKey);
            if (acting && told && ![told isEqual:running[bundle]]) { tellActing(tile, NO, 0); acting = NO; }
            if (!acting) tellActing(tile, YES, running[bundle].intValue);
            objc_setAssociatedObject(tile, &toldKey, running[bundle], OBJC_ASSOCIATION_RETAIN);
            // Also for a tile the Dock has made act as the process: it does not give that one its dot. A dot that is there stays.
            ((void (*)(id, SEL))objc_msgSend)(tile, sel_registerName("addIndicator"));
            // The Dock's own bar is laid out again only for a new dot.
            if (!own || dotOf(tile) != dot) changed = YES;
        } else if (acting) {
            ((void (*)(id, SEL))objc_msgSend)(tile, sel_registerName("removeIndicator"));
            tellActing(tile, NO, 0);
            changed = YES;
        }
    }
    if (changed) {
        ((void (*)(id, SEL))objc_msgSend)(bar, sel_registerName("modeChangedFromHiddenToNormal"));
        // A second bar's animation thread is not woken by that call, and the dot would stay on screen until the pointer came.
        wake(bar);
    }
}

static void arrangeNow(void);
/// Arranges the bars if the app is one of a zone.
static void arrangeFor(NSString *bundle) {
    if (editorButtons) return arrangeNow();   // its icon goes out of sight
    for (NSArray *entry in groups) if ([entry[2] isEqualToString:bundle]) { arrangeNow(); break; }
}
/// How long the Dock is let do its part when an app starts or ends, before the bars are arranged.
static const int64_t dockDone = 600 * NSEC_PER_MSEC;
static void giveFinderDot(id bar);
static void (*oldDragLeave)(id, SEL, void *);
/// An icon let go over another bar: that bar holds the place it had opened until the bars are arranged, and the icon goes in there in the same step. Closed at once,
/// the place would shut and open again, the icon travelling in from where its tile last stood.
static id landing;
static NSString *landingBundle;
static id landed; // the tile that goes in with the next arrangement
static void land(void) {
    id over = landing;
    NSString *bundle = landingBundle;
    landing = nil; landingBundle = nil;
    if (!over) return;
    // The Dock's own bar may have closed its place already.
    BOOL open = ((BOOL (*)(id, SEL))objc_msgSend)(over, sel_registerName("dummyTileInDock"));
    CALayer *spot = open ? layerOfTile(send0(over, "dummyTile")) : nil;
    CGPoint at = spot.position;
    static struct { BOOL flag; unsigned value; } none;
    if (open) DockBarsAs(over, ^{ oldDragLeave(over, sel_registerName("handleDockEventDragLeave:"), &none); });
    for (PaneFlipBarGroups *state in states) {
        CALayer *arrives = state->bar == over && bundle ? layerOfTile(state->hidden[bundle]) : nil;
        if (!arrives) continue;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        if (spot) arrives.position = at;
        [CATransaction commit];
        landed = state->hidden[bundle];
    }
}
/// While the button is down a tile may be in the pointer's hand, and until the Dock has taken the drop the place it opened is held by a tile of its own: the bars are left as they are.
static BOOL held(void) {
    if (CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft)) return YES;
    SEL dummy = sel_registerName("dummyTileInDock");
    for (PaneFlipBarGroups *state in states)
        if (state->bar != landing && [state->bar respondsToSelector:dummy] && ((BOOL (*)(id, SEL))objc_msgSend)(state->bar, dummy)) return YES;
    return NO;
}

static PaneFlipBarGroups *stateOf(id bar) {
    for (PaneFlipBarGroups *each in states) if (each->bar == bar) return each;
    return nil;
}

/// The zone a place among a bar's tiles is in (0: none) and the app it is after.
static NSInteger zoneAt(PaneFlipBarGroups *state, NSArray *tiles, NSUInteger at, NSString **after) {
    *after = nil;
    for (NSUInteger i = at; i > 0; i--) {
        NSUInteger spacer = [state->spacers indexOfObjectIdenticalTo:tiles[i - 1]];
        if (spacer != NSNotFound) return spacer < state->zones.count ? state->zones[spacer].integerValue : 0;
        if (!*after) *after = bundleOf(tiles[i - 1]);
    }
    return state->zones.count ? state->zones[0].integerValue : 0;
}

/// The Dock may deliver mouse-up to the source bar even when the pointer is over another display's bar.
/// Find the target tile in that bar's own layer coordinates so the app receives the destination zone.
static NSInteger zoneAtDropPoint(PaneFlipBarGroups *state, CGPoint screenPoint, NSString **after, NSString *skipBundle) {
    *after = nil;
    id bar = state->bar;
    CGDirectDisplayID displayID = [[bar valueForKeyPath:@"display.identifier"] unsignedIntValue];
    CGRect display = CGDisplayBounds(displayID);
    if (!CGRectContainsPoint(display, screenPoint)) return 0;
    CALayer *floor = send0(state->follower, "floor");
    CALayer *root = rootOf(floor);
    if (!root) return 0;
    CGPoint point = CGPointMake(screenPoint.x - display.origin.x, CGRectGetMaxY(display) - screenPoint.y);
    NSArray *tiles = [tilesOf(bar) copy];
    NSUInteger nearest = NSNotFound;
    CGFloat nearestDistance = INFINITY;
    for (NSUInteger i = 0; i < tiles.count; i++) {
        if (skipBundle && [bundleOf(tiles[i]) isEqualToString:skipBundle]) continue;
        CALayer *layer = layerOfTile(tiles[i]);
        if (!layer) continue;
        CALayer *visual = layer.presentationLayer ?: layer;
        CGRect frame = [visual.superlayer convertRect:visual.frame toLayer:root];
        CGFloat dx = MAX(0, MAX(CGRectGetMinX(frame) - point.x, point.x - CGRectGetMaxX(frame)));
        CGFloat dy = MAX(0, MAX(CGRectGetMinY(frame) - point.y, point.y - CGRectGetMaxY(frame)));
        CGFloat distance = dx * dx + dy * dy;
        if (distance < nearestDistance) { nearest = i; nearestDistance = distance; }
    }
    if (nearest == NSNotFound) return 0;
    return zoneAt(state, tiles, nearest + 1, after);
}

/// The place a bar had open for the dragged icon when the icon left the bar: an icon let go over another bar leaves it just before the drop, which the Dock gives to the icon's own bar.
static id leftBar;
static NSInteger leftZone;
static NSString *leftAfter;
/// Until the empty zones' heads stand, a bar keeps the place of the icon that left it: the Dock closing it while the heads go in throws the tiles about.
static const CFTimeInterval headsTime = 0.55;
static CFTimeInterval dragStart;
/// The zone the dragged icon came from, read where the Dock first opens its place: 0 is the tiles without a zone.
static NSInteger dragSourceZone;
static BOOL dragSourceKnown;
static unsigned enters;
/// The tile before the dragged icon's place when the drag began (nil: it stood first).
static id placeAfter;
static void (*oldDragEnter)(id, SEL, void *);
static void dragEnter(id self, SEL _cmd, void *event) {
    enters++;
    @synchronized (states) { leftBar = nil; leftAfter = nil; }
    oldDragEnter(self, _cmd, event);
}
static void noteLeft(id self);
static void (*oldDragLeave)(id, SEL, void *);
static void dragLeave(id self, SEL _cmd, void *event) {
    noteLeft(self);
    // Let go here, the icon's drop is taken by the animation thread of the bar it came from, which may be asleep with the pointer elsewhere.
    id source = dragSourceBar;
    if (source && source != self)
        for (int frame = 1; frame < 6; frame++)
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, frame * 16 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ wake(source); });
    CFTimeInterval wait = dragStart + headsTime - CACurrentMediaTime();
    if (wait <= 0) return oldDragLeave(self, _cmd, event);
    unsigned entered = enters;
    typedef struct { BOOL flag; unsigned value; } Leave;
    __block Leave left = *(Leave *)event;   // the Dock's event is gone by then, and with zeros the place stays open
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        // Back in a bar, or the drop has closed the place itself: nothing is left to close.
        if (entered != enters || !((BOOL (*)(id, SEL))objc_msgSend)(self, sel_registerName("dummyTileInDock"))) return;
        DockBarsAs(self, ^{ oldDragLeave(self, _cmd, &left); });
        // With the pointer at rest the Dock's animation thread may be asleep.
        wake(self);
    });
}
static void noteLeft(id self) {
    @try {
        PaneFlipBarGroups *state = stateOf(self);
        if (state && groups.count && ((BOOL (*)(id, SEL))objc_msgSend)(self, sel_registerName("dummyTileInDock"))) {
            NSArray *tiles = [tilesOf(self) copy];
            NSUInteger at = [tiles indexOfObjectIdenticalTo:send0(self, "dummyTile")];
            if (at != NSNotFound) {
                NSString *after = nil;
                NSInteger zone = zoneAt(state, tiles, at, &after);
                @synchronized (states) { leftBar = self; leftZone = zone; leftAfter = after; }
            }
        }
    } @catch (id exception) { os_log_error(groupsLog(), "groups: drag leave threw %{public}@", exception); }
}

/// A tile of a bar was dropped. The zone it came from, the zone it is in now (of its own bar, or of the bar it was let go over) and the app it stands after are told to the app, which changes the zones' apps;
/// the new groups file then arranges the bars. A zone is 0 for the tiles without a zone: from a zone there is a Remove From Zone, onto one an Add To Zone (the app's zone items do the same).
/// A drop that says nothing (among the tiles without a zone, of an app in no zone) is arranged back at once.
static void dropped(id bar, NSString *sourceDisplay, NSInteger source, id tile, NSInteger target, NSString *after) {
    PaneFlipBarGroups *state = stateOf(bar);
    NSString *bundle = bundleOf(tile);
    if (!state || !groups.count || !bundle || !sourceDisplay) return;
    state->failures = 0;
    if (!source && !target) {
        os_log_info(groupsLog(), "groups: drop has no source or target zone (source %ld, target %ld)", (long)source, (long)target);
        arrangeNow();
        return;
    }
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/drop"];
    NSString *text = [NSString stringWithFormat:@"%@ %ld %ld %@ %@", sourceDisplay, (long)source, (long)target, bundle, after ?: @"-"];
    if ([text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]) notify_post("dev.paneflip.dockPayload.drop");
    // Nothing comes back when the app refuses the drop: the tiles go back then.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ arrangeNow(); });
}
/// The Dock's FloatRect stores its two corners rather than origin and size.
typedef struct { float minX, minY, maxX, maxY; } DockFloatRect;

/// An icon let go where no place opens (a button, the Trash) is put in as one let go outside the Dock is: at its own place, flying back to it (`insert`).
static BOOL dropsBack;
static BOOL offZones(id bar, CGPoint point);
static void (*oldDrop)(id, SEL, DockFloatRect, id, unsigned, void *);
static void drop(id self, SEL _cmd, DockFloatRect rect, id tile, unsigned position, void *context) {
    // The Dock may deliver a cross-display drop to either the source bar or the bar under the pointer.
    // Resolve the source while its tile-to-zone mapping is still intact, before the original drop moves it.
    id sourceBar;
    @synchronized (states) { sourceBar = dragSourceBar ?: self; dragSourceBar = nil; }
    NSString *sourceDisplay = displayOf(sourceBar);
    // Where the icon was dragged from, read when the drag began (the Dock takes the tile out of its bar while it is dragged): a place among the
    // tiles without a zone is a drop from no zone (0), even when the app is in a zone elsewhere.
    BOOL sourceKnown;
    NSInteger sourceZone;
    @synchronized (states) { sourceKnown = dragSourceKnown; sourceZone = dragSourceZone; dragSourceKnown = NO; }
    NSInteger source = sourceZone;
    if (!sourceKnown) {
        NSString *bundle = bundleOf(tile);
        NSInteger copiedSource = 0;
        PaneFlipBarGroups *from = stateOf(sourceBar);
        for (NSArray *entry in from ? from->shown : nil) {
            if (![entry[2] isEqualToString:bundle]) continue;
            if (![entry[1] boolValue]) { source = [entry[0] integerValue]; break; }
            if (!copiedSource) copiedSource = [entry[0] integerValue];
        }
        if (!source) source = copiedSource;
    }
    // The place the Dock holds open for the icon is the gap the drag showed; the pointer may have moved on by now, so it is read before the Dock closes it.
    NSInteger shownZone = 0;
    BOOL placeShown = NO;
    NSString *shownAfter = nil;
    PaneFlipBarGroups *own = stateOf(self);
    if (own && ((BOOL (*)(id, SEL))objc_msgSend)(self, sel_registerName("dummyTileInDock"))) {
        NSArray *tiles = [tilesOf(self) copy];
        NSUInteger shown = [tiles indexOfObjectIdenticalTo:send0(self, "dummyTile")];
        if (shown != NSNotFound) { placeShown = YES; shownZone = zoneAt(own, tiles, shown, &shownAfter); }
    }
    // The bar under the pointer may still hold the place open: its leave comes before or after the drop.
    CGEventRef pointer = CGEventCreate(NULL);
    CGPoint location = CGEventGetLocation(pointer);
    CGPoint dropCenter = CGPointMake((rect.minX + rect.maxX) * 0.5, (rect.minY + rect.maxY) * 0.5);
    CFRelease(pointer);
    BOOL off = NO;
    for (PaneFlipBarGroups *state in states) {
        if (!CGRectContainsPoint([[state->bar valueForKey:@"inBarRect"] rectValue], location)) continue;
        if (sourceKnown && offZones(state->bar, location)) off = YES;
        else if (state->bar != self) noteLeft(state->bar);
    }
    id over = nil;
    NSInteger overZone = 0;
    NSString *overAfter = nil;
    @synchronized (states) { over = leftBar; overZone = leftZone; overAfter = leftAfter; leftBar = nil; leftAfter = nil; }
    if (over == self) over = nil;
    if (over && (off || !CGRectContainsPoint([[over valueForKey:@"inBarRect"] rectValue], location))) over = nil;
    if (!over && !off) {
        for (PaneFlipBarGroups *target in states) {
            CGRect targetRect = [[target->bar valueForKey:@"inBarRect"] rectValue];
            BOOL isSource = target->bar == sourceBar;
            BOOL inside = CGRectContainsPoint(targetRect, location);
            CGPoint targetPoint = inside ? location : dropCenter;
            if (isSource || !CGRectContainsPoint(targetRect, targetPoint)) continue;
            NSString *after = nil;
            NSInteger targetZone = zoneAtDropPoint(target, targetPoint, &after, nil);
            if (!targetZone) continue;
            over = target->bar;
            overZone = targetZone;
            overAfter = after;
            break;
        }
    }
    static struct { BOOL flag; unsigned value; } none;
    // The icon's own bar may still hold a place open where the icon last was in it: without it the Dock puts the icon back where it came from.
    if ((over || off) && ((BOOL (*)(id, SEL))objc_msgSend)(self, sel_registerName("dummyTileInDock"))) DockBarsAs(self, ^{ oldDragLeave(self, sel_registerName("handleDockEventDragLeave:"), &none); });
    // On a button, or a zone's icon where the bar opens no place (the Trash): the icon goes back to its own bar and place.
    if (off || (!over && !placeShown && source && self == sourceBar)) {
        dropsBack = YES;
        DockBarsAs(sourceBar, ^{ oldDrop(sourceBar, _cmd, rect, tile, position, context); });
        dropsBack = NO;
        return;   // the end of the drag arranges the bars, once the icon has landed (afterDrag)
    }
    // Over another bar the global may be that bar, and the drop's end would take the place that bar holds open.
    if (over && self != dockBar) DockBarsAs(self, ^{ oldDrop(self, _cmd, rect, tile, position, context); });
    else oldDrop(self, _cmd, rect, tile, position, context);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (over) {
            landing = over; landingBundle = bundleOf(tile);
            // Also without a drag of ours to end it (no zone is empty).
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (landing == over) arrangeNow(); });
        }
        @try {
            NSArray *tiles = [tilesOf(self) copy];
            NSUInteger at = [tiles indexOfObjectIdenticalTo:tile];
            NSString *after = overAfter;
            PaneFlipBarGroups *state = stateOf(self);
            if (over) dropped(self, sourceDisplay, source, tile, overZone, after);
            else if (state) {
                NSInteger zone = at == NSNotFound ? 0 : zoneAt(state, tiles, at, &after);
                // An app coming from no zone may be put back among the tiles without a zone (or have its tile replaced): the place shown says where it was let go,
                // and without one the pointer does.
                if (!source && shownZone) { zone = shownZone; after = shownAfter; }
                else if (!zone || !source) {
                    NSString *pointedAfter = nil;
                    NSInteger pointed = zoneAtDropPoint(state, location, &pointedAfter, bundleOf(tile));
                    if (pointed) { zone = pointed; after = pointedAfter; }
                }
                // The Trash is not the area of the tiles without a zone: a zone's app let go there is not taken out of it.
                NSUInteger trash = trashIndexOf(tiles);
                if (zone || trash == NSNotFound || at < trash) dropped(self, sourceDisplay, source, tile, zone, after);
                else arrangeNow();
            }
        } @catch (id exception) { os_log_error(groupsLog(), "groups: drop threw %{public}@", exception); }
    });
}

/// The Dock opens a place for a dragged icon only between Finder and the Trash. In the zones' groups Finder stands anywhere and a second bar has no Trash: that one limit is not applied.
static void (*oldInserting)(id, SEL, BOOL);
static void setInserting(id self, SEL _cmd, BOOL value) {
    uintptr_t from = (uintptr_t)__builtin_return_address(0) & 0x7fffffffff;
    if (!value && groups.count && outsideDragAt && from == outsideDragAt + (uintptr_t)DockSlide()) return;
    oldInserting(self, _cmd, value);
}

/// The Dock opens a place for a dragged icon in an empty zone as in any other, beside the zone's room. It places that tile in every frame of a drag and then, before it lays the tiles out, clears the bar's
/// `anySqueeze`: there the room gives its width to what stands in its zone.
static void fitRooms(id bar) {
    PaneFlipBarGroups *state = stateOf(bar);
    if (!state) return;
    NSArray *rooms, *heads;
    @synchronized (state) {
        if (!state->rooms.count) return;
        rooms = [state->rooms copy]; heads = [state->spacers copy];
    }
    NSArray *tiles = [tilesOf(bar) copy];
    id dummy = ((BOOL (*)(id, SEL))objc_msgSend)(bar, sel_registerName("dummyTileInDock")) ? send0(bar, "dummyTile") : nil;
    id tail = tailOf(state);
    int count = (int)tiles.count;
    char kinds[count + 1];
    float widths[count + 1];
    for (int i = 0; i < count; i++) {
        // The end tile is not room: it always stands there.
        kinds[i] = [rooms indexOfObjectIdenticalTo:tiles[i]] != NSNotFound ? 'r' : [heads indexOfObjectIdenticalTo:tiles[i]] != NSNotFound || tiles[i] == tail ? 'h' : tiles[i] == dummy ? 'd' : 't';
        float *squeeze = squeezeOf(tiles[i]);
        // The button of the apps that are not running is narrow but never dragged away: its zone is not empty.
        widths[i] = squeeze && [state->closed.allValues indexOfObjectIdenticalTo:tiles[i]] == NSNotFound ? squeeze[0] : 1;
    }
    for (int i = 0; i < count; i++) {
        float *squeeze = kinds[i] == 'r' ? squeezeOf(tiles[i]) : NULL;
        if (!squeeze) continue;
        float units = DockRoomWidth(kinds, widths, count, i);
        BOOL narrow = objc_getAssociatedObject(tiles[i], &narrowKey) != nil;
        // A whole room is the Dock's to open.
        if (units == 1 && !narrow) continue;
        if (!narrow) os_log_info(groupsLog(), "groups: an empty zone's room takes the dragged icon's place");
        setSqueeze(squeeze, units);
        objc_setAssociatedObject(tiles[i], &narrowKey, units == 1 ? nil : @YES, OBJC_ASSOCIATION_RETAIN);
    }
}
static void (*oldAnySqueeze)(id, SEL, BOOL);
static void anySqueeze(id self, SEL _cmd, BOOL value) {
    oldAnySqueeze(self, _cmd, value);
    if (!value) @try { fitRooms(self); } @catch (id exception) { os_log_error(groupsLog(), "groups: room threw %{public}@", exception); }
}

/// Whether a point of the screen is where a bar opens no place for a dragged icon: left of the first zone's number, which is no zone (a place there would be the first zone's), and over the end button (the last zone's).
// shortcut: a Dock at the bottom only, as the heads' lines are; compare along y for a Dock at a side.
static BOOL offZones(id bar, CGPoint point) {
    PaneFlipBarGroups *state = stateOf(bar);
    if (state && state->editing) return YES;
    if (!state || ((long (*)(id, SEL))objc_msgSend)(bar, sel_registerName("barOrientation"))) return NO;
    id head;
    @synchronized (state) { head = state->spacers.firstObject; }
    CALayer *root = send0(send0(bar, "dockWindow"), "layer"), *tail = layerOfTile(tailOf(state));
    if (!head || !root) return NO;
    CGFloat x = point.x - CGDisplayBounds([[bar valueForKeyPath:@"display.identifier"] unsignedIntValue]).origin.x;
    if (tail.superlayer && x > CGRectGetMinX([tail.superlayer convertRect:tail.frame toLayer:root])) return YES;
    // Only a head the bar begins with: with only empty zones the heads stand after the other tiles.
    id dummy = ((BOOL (*)(id, SEL))objc_msgSend)(bar, sel_registerName("dummyTileInDock")) ? send0(bar, "dummyTile") : nil;
    NSArray *tiles = [tilesOf(bar) copy];
    NSUInteger first = tiles.count && tiles[0] == dummy ? 1 : 0;
    if (first < tiles.count && isToolTile(state, tiles[first])) first++;
    if (first >= tiles.count || tiles[first] != head) return NO;
    CALayer *layer = layerOfTile(head);
    return layer.superlayer && x < CGRectGetMidX([layer.superlayer convertRect:layer.frame toLayer:root]);
}
/// The Dock asks its bar's `inserting` before it opens the place or closes the one it has.
static BOOL (*oldIsInserting)(id, SEL);
static BOOL isInserting(id self, SEL _cmd) {
    if (!oldIsInserting(self, _cmd)) return NO;
    @try {
        CGEventRef pointer = CGEventCreate(NULL);
        CGPoint location = CGEventGetLocation(pointer);
        CFRelease(pointer);
        return !offZones(self, location);
    } @catch (id exception) { os_log_error(groupsLog(), "groups: inserting threw %{public}@", exception); }
    return YES;
}

/// The Dock puts tiles into a second bar by itself (an app that starts): one that does not belong there is not shown, and the bar is arranged again.
static BOOL (*oldUpdate)(id, SEL, void *, void *, void *);
static BOOL update(id self, SEL _cmd, void *context, void *show, void *transaction) {
    BOOL result = oldUpdate(self, _cmd, context, show, transaction);
    if (self == dockBar || held()) return result;
    for (PaneFlipBarGroups *state in states) {
        if (state->bar != self) continue;
        NSHashTable *allowed;
        @synchronized (state) { allowed = state->allowed; }
        if (!allowed) break;
        BOOL strange = NO;
        for (id tile in tilesOf(self))
            if (![allowed containsObject:tile]) { showTile(tile, NO); strange = YES; }
        if (strange) {
            @synchronized (state) { state->allowed = nil; }
            dispatch_async(dispatch_get_main_queue(), ^{ arrangeNow(); });
        }
    }
    return result;
}

/// The Dock puts the tile of an app that starts into every bar by itself. Into its own bar not for an app whose zones are on other displays only, and into a second bar only for an app of that display's zones:
/// that insertion is not made at all, as even a tile taken out right after makes the bar open a place for it and close it again.
static void (*oldInsert)(id, SEL, id, long long, id);
static BOOL keptOut(id bar, id tile) {
    NSString *bundle = bundleOf(tile), *display = bundle ? displayOf(bar) : nil;
    BOOL here = NO, foreign = NO;
    for (NSArray *entry in groups)
        if ([entry[2] isEqualToString:bundle]) { if ([entry[3] isEqualToString:display]) here = YES; else foreign = YES; }
    if (!bundle || here) return NO;
    BOOL allowed = systemSettingsAllowed(bundle, here);
    if (allowed && (!groups.count || (bar == dockBar && !foreign))) return NO;
    for (PaneFlipBarGroups *state in states) {
        if (state->bar != bar) continue;
        // A process tile is the Dock's to end (a second bar keeps a stale one): it is not parked for a zone to take up later.
        if (!state->hidden[bundle] && !(bar != dockBar && isKind(tile, @"DOCKProcessTile"))) state->hidden[bundle] = tile;
        showTile(tile, NO);
        return YES;
    }
    return NO;
}
/// How long the Dock takes to make room for tiles, and a head to fade.
static const int64_t roomTime = 350 * NSEC_PER_MSEC, fadeTime = 180 * NSEC_PER_MSEC;
/// How long an icon let go takes to fly back to its tile; a tile that moves meanwhile makes it turn on the way.
static const CFTimeInterval flightTime = 0.8;
/// The tile of the icon let go outside the Dock, whose flight back is not over yet: the heads and rooms wait for it, so the bar does not move under it.
static id returningTile;
static CFTimeInterval returnTime;
static id rectProperty(id tile) {
    static Ivar rect;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ Class tileClass = objc_getClass("Tile"); rect = tileClass ? class_getInstanceVariable(tileClass, "_rect") : NULL; });
    return rect && tile ? object_getIvar(tile, rect) : nil;
}
static BOOL rectFlying(id tile) {
    id property = rectProperty(tile);
    return property && (*((unsigned char *)(__bridge void *)property + 0x8) & 1);
}
/// Once the icon is let go and its drop is taken: the heads of the zones that are still empty go out of sight, and then their room closes.
static void afterDrag(void) {
    static int waited;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (held()) {
            // A bar the icon only passed over is not told of the drag's end, and keeps a place open: once the button has been up for a while, it is told.
            waited = CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft) ? 0 : waited + 1;
            SEL dummy = sel_registerName("dummyTileInDock");
            if (waited >= 3 && oldDragLeave)
                for (PaneFlipBarGroups *state in states) {
                    id bar = state->bar;
                    static struct { BOOL flag; unsigned value; } none;
                    if (((BOOL (*)(id, SEL))objc_msgSend)(bar, dummy)) DockBarsAs(bar, ^{ oldDragLeave(bar, sel_registerName("handleDockEventDragLeave:"), &none); });
                }
            return afterDrag();
        }
        waited = 0;
        if (CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGEventLeftMouseUp) < flightTime) return afterDrag();
        // Arranged before the Dock has taken the drop, the bar would get a tile of its own for the icon and the icon itself would not be shown.
        if (dragSourceBar && returnTime < dragStart && CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGEventLeftMouseUp) < 2 * flightTime) {
            wake(dragSourceBar);
            return afterDrag();
        }
        // The flight starts when the Dock takes the drop, which can be well after the button went up: the bar is not touched while the icon is in the air.
        if (returningTile) {
            if (rectFlying(returningTile) && CACurrentMediaTime() < returnTime + 3) return afterDrag();
            returningTile = nil;
        }
        for (PaneFlipBarGroups *state in states)
            @try {
                [state->veiled removeAllObjects];
                drawLines(state);
            } @catch (id exception) { os_log_error(groupsLog(), "groups: drag end threw %{public}@", exception); }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, fadeTime), dispatch_get_main_queue(), ^{
            dragging = NO;
            for (PaneFlipBarGroups *state in states) [state->veiled removeAllObjects];
            arrangeNow();
        });
    });
}
static void dragBegan(void) {
    if (dragging || !groups.count) return;
    dragging = YES;
    afterDrag();
    // Only the heads are put in: an arrangement would move or take out the tile that holds the place the Dock has opened.
    for (PaneFlipBarGroups *state in states) {
        @try {
            id bar = state->bar;
            NSArray *before = [tilesOf(bar) copy];
            for (NSArray *entry in state->shown) {
                if (![entry[2] isEqualToString:@"-"] || [state->zones containsObject:entry[0]]) continue;
                NSUInteger k = 0;
                while (k < state->zones.count && state->zones[k].integerValue && state->zones[k].integerValue < [entry[0] integerValue]) k++;
                NSUInteger at = k < state->zones.count ? [tilesOf(bar) indexOfObjectIdenticalTo:state->spacers[k]] : tilesOf(bar).count;
                // Nothing goes after the tail.
                if (k == state->zones.count && tailOf(state) && [tilesOf(bar) lastObject] == tailOf(state)) at--;
                id spacer = at == NSNotFound ? nil : spacerFor(state, entry[0], NO);
                if (!spacer) continue;
                @synchronized (state) { [state->spacers insertObject:spacer atIndex:k]; }
                [state->numbers insertObject:entry[4] atIndex:k];
                [state->zones insertObject:entry[0] atIndex:k];
                [state->veiled addObject:spacer];
                @synchronized (state) { [state->allowed addObject:spacer]; }
                ((void (*)(id, SEL, id, long long, id))objc_msgSend)(bar, sel_registerName("insertTile:atIndex:forReason:"), spacer, (long long)at, reason);
                // Type 0 is the Dock's spacer as wide as an icon: the place the icon can be let go in.
                id room = spacerFor(state, entry[0], YES);
                if (!room) continue;
                @synchronized (state) { [state->rooms addObject:room]; }
                @synchronized (state) { [state->allowed addObject:room]; }
                ((void (*)(id, SEL, id, long long, id))objc_msgSend)(bar, sel_registerName("insertTile:atIndex:forReason:"), room, (long long)at + 1, reason);
            }
            // The empty zones' heads stand: their room comes now.
            for (NSArray *entry in state->shown) {
                if (![entry[2] isEqualToString:@"-"] || ![state->zones containsObject:entry[0]]) continue;
                NSUInteger k = [state->zones indexOfObject:entry[0]];
                NSUInteger at = [tilesOf(bar) indexOfObjectIdenticalTo:state->spacers[k]];
                id room = at == NSNotFound ? nil : spacerFor(state, entry[0], YES);
                if (!room || [state->rooms indexOfObjectIdenticalTo:room] != NSNotFound) continue;
                @synchronized (state) { [state->rooms addObject:room]; [state->allowed addObject:room]; }
                ((void (*)(id, SEL, id, long long, id))objc_msgSend)(bar, sel_registerName("insertTile:atIndex:forReason:"), room, (long long)at + 1, reason);
            }
            // A zone with one icon is empty while that icon is dragged away: its room stands at no width until then (fitRooms).
            NSCountedSet *icons = [NSCountedSet set];
            for (NSArray *entry in state->shown)
                if (![entry[2] isEqualToString:@"-"]) [icons addObject:entry[0]];
            for (NSNumber *zone in icons) {
                NSUInteger k = [icons countForObject:zone] == 1 ? [state->zones indexOfObject:zone] : NSNotFound;
                NSUInteger at = k == NSNotFound ? NSNotFound : [tilesOf(bar) indexOfObjectIdenticalTo:state->spacers[k]];
                id room = at == NSNotFound ? nil : spacerFor(state, zone, YES);
                if (!room) continue;
                @synchronized (state) { [state->rooms addObject:room]; [state->allowed addObject:room]; }
                ((void (*)(id, SEL, id, long long, id))objc_msgSend)(bar, sel_registerName("insertTile:atIndex:forReason:"), room, (long long)at + 1, reason);
            }
            layOut(bar, before);
            // The bar the icon is not dragged in may be asleep.
            wake(bar);
            drawLines(state);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, roomTime), dispatch_get_main_queue(), ^{
                @try { [state->veiled removeAllObjects]; drawLines(state); } @catch (id exception) {}
            });
        } @catch (id exception) { os_log_error(groupsLog(), "groups: drag threw %{public}@", exception); }
    }
}
/// The Dock moves a tile to its new place over time (`_x`: from, now and to, in tiles), and the flight back aims at wherever the tile is on that way: the
/// returning tile, which stood at another place before the heads went in, is put at its place at once, so it flies straight there.
static void placeAtOnce(id tile) {
    static Ivar x;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        x = class_getInstanceVariable(objc_getClass("Tile"), "_x");
        if (x && !strstr(ivar_getTypeEncoding(x) ?: "", "DockFloatAnimatedProperty")) x = NULL;
    });
    char *property = x && tile ? (__bridge void *)object_getIvar(tile, x) : NULL;
    if (!property) return;
    float *value = (float *)(property + 0xc);
    value[0] = value[1] = value[2];
}
static void tilesChanged(void);
static void insert(id self, SEL _cmd, id tile, long long index, id why) {
    // While the heads go in the Dock picks the place anew from tiles that are still on their way: it stays where it was.
    // An icon let go outside the Dock comes back by its old number, which the heads put in since have made another place's: it would fly there and then on.
    BOOL returning = why != reason && (dropsBack || (self == dragSourceBar && [why isEqual:@"TileMouseDragged() found"]));
    if (returning || self == dragSourceBar) {
        if (returning || (CACurrentMediaTime() < dragStart + headsTime && [why isEqualToString:@"handleDragging() new dummy"])) {
            NSUInteger at = placeAfter ? [tilesOf(self) indexOfObjectIdenticalTo:placeAfter] : NSNotFound;
            // A place the Dock gives is kept when the tile that stood before the icon is gone (never the bar's start, which is another place).
            long long place = at == NSNotFound ? index : (long long)at + 1;
            index = place;
            // The clean-up waits for this flight to end (rectFlying).
            if (returning) { returningTile = tile; returnTime = CACurrentMediaTime(); }
        }
    }
    if ([why isKindOfClass:[NSString class]] && [why isEqualToString:@"TileMouseDragged() dummy tile"]) {
        @synchronized (states) { dragSourceBar = self; }
        DockBarsDragFrom(self);
        dragStart = CACurrentMediaTime();
        placeAfter = index ? tilesOf(self)[index - 1] : nil;
        // The place the Dock opens first is where the icon was: its zone is the drag's source (0: without a zone).
        PaneFlipBarGroups *from = stateOf(self);
        NSString *sourceAfter = nil;
        dragSourceZone = from && index != NSNotFound ? zoneAt(from, [tilesOf(self) copy], (NSUInteger)index, &sourceAfter) : 0;
        dragSourceKnown = from != nil;
        dispatch_async(dispatch_get_main_queue(), ^{ dragBegan(); });
    }
    // A second bar's tile of one of its display's zone apps is the kept-like tile the arrangement makes: the Dock's process tile is not let in at all,
    // as even one taken out right after makes the bar open a place for it. On the Dock's own bar the arrangement turns it into that tile.
    if (why != reason && self != dockBar && isKind(tile, @"DOCKProcessTile")) {
        NSString *bundle = bundleOf(tile), *display = displayOf(self);
        for (NSArray *entry in groups)
            if ([entry[2] isEqualToString:bundle] && [entry[3] isEqualToString:display]) {
                showTile(tile, NO);
                dispatch_async(dispatch_get_main_queue(), ^{ arrangeNow(); });
                return;
            }
    }
    if (why != reason && NSThread.isMainThread && keptOut(self, tile)) {
        // The app has started: a second bar's running dot comes with an arrangement.
        dispatch_async(dispatch_get_main_queue(), ^{ arrangeNow(); });
        return;
    }
    // A second bar has no separator, so the Dock asks for a place (NSNotFound) that its own call traps on.
    long long count = (long long)tilesOf(self).count;
    if (index < 0 || index > count) index = count;
    // The Trash is no longer the bar's last tile (the end button follows it), so a tile the Dock counts from the end (a minimized window,
    // a folder) would land between them: it goes before the Trash. A dragged icon's place stays where the Dock opens it, as `drop` reads it.
    BOOL dummy = [why isKindOfClass:[NSString class]] && [why containsString:@"dummy"];
    if (self == dockBar && why != reason && !dummy) {
        NSUInteger trash = trashIndexOf(tilesOf(self));
        if (trash != NSNotFound && index > (long long)trash) index = (long long)trash;
    }
    // Nor does a tile the Dock puts in itself (the place a dragged icon opens) go after the tail.
    PaneFlipBarGroups *into = why != reason ? stateOf(self) : nil;
    if (into && index == count && count && tilesOf(self).lastObject == tailOf(into)) index--;
    oldInsert(self, _cmd, tile, index, why);
    if (returning) {
        // The tile is let in with its layer still at its place and the flight's first frame comes later: it would show there for that moment.
        if ([tile respondsToSelector:sel_registerName("updateRect")]) ((void (*)(id, SEL))objc_msgSend)(tile, sel_registerName("updateRect"));
        placeAtOnce(tile);
        // A second bar's animation thread may be asleep, with the pointer elsewhere: the icon would not fly.
        wake(self);
        // The layout that sets the move runs on the Dock's animation thread, in one of the next frames.
        for (int frame = 0; frame < 6; frame++)
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, frame * 16 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ placeAtOnce(tile); });
    }
    // A zone's app never stands as the Dock's process tile: the arrangement turns it into its kept-like tile.
    if (why != reason && isKind(tile, @"DOCKProcessTile")) {
        NSString *bundle = bundleOf(tile);
        dispatch_async(dispatch_get_main_queue(), ^{ arrangeFor(bundle); });
    }
    if (why != reason && !dummy && !returning) tilesChanged();
    // Nothing else is seen beside the editor's buttons, not for a moment either.
    if (why != reason && into && into->editing) dispatch_async(dispatch_get_main_queue(), ^{ arrangeNow(); });
}

/// The window that carries a dragged icon outside the Dock writes "Remove" under it, as it is made. A zone's app is not removed by letting it go there: it goes back.
static BOOL dragsZoned, draggedZoned;
/// Let go outside the Dock, a zone's icon is not removed (the arrangement would only put it back, from the bar's end): it flies back to its place.
/// Asked while the button is still down, the answer stays the Dock's, so it shows its label (setString).
static BOOL (*oldCanRemove)(id, SEL);
static BOOL canRemove(id self, SEL _cmd) {
    if (draggedZoned && !CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft)) return NO;
    return oldCanRemove(self, _cmd);
}
static void (*oldSetString)(id, SEL, id);
static void setString(id self, SEL _cmd, id string) {
    if (dragsZoned && [string isEqual:[NSBundle.mainBundle localizedStringForKey:@"Remove" value:nil table:nil]]) {
        NSString *file = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/label-back"];
        string = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil] ?: string;
    }
    oldSetString(self, _cmd, string);
}
typedef struct { double first, second; } Press;
static id (*oldDragWindow)(id, SEL, CGRect, id, id, Press);
static id dragWindow(id self, SEL _cmd, CGRect frame, id tile, id other, Press press) {
    NSString *bundle = bundleOf(tile);
    draggedZoned = NO;
    for (NSArray *entry in groups)
        if ([entry[0] integerValue] && [entry[2] isEqualToString:bundle]) dragsZoned = draggedZoned = YES;
    self = oldDragWindow(self, _cmd, frame, tile, other, press);
    dragsZoned = NO;
    return self;
}

/// Makes the running apps' tiles of the Dock's own bar those PaneFlip's list would have, before anything is saved into it: an app of a zone or of the list
/// gets a kept tile with the Dock's own "Keep in Dock", another kept one gets its process tile with "Remove from Dock" (the Dock built its bar from the
/// user's list before the payload came). Once for a new Dock, then only for apps that join or leave a zone, so the user's own Keep and Remove stand.
/// The Dock does both on the main queue later, so this returns YES for the arrangement to come after them.
static BOOL keepZonedApps(NSSet<NSString *> *zoned) {
    static NSSet<NSString *> *last;
    SEL keep = sel_registerName("convertProcessTileToFileTileAsProcess:isRecent:"), drop = sel_registerName("convertFileTileToProcessTile:openIconCache:");
    if (![dockBar respondsToSelector:keep] || ![dockBar respondsToSelector:drop]) return NO;
    NSString *display = displayOf(dockBar);
    NSMutableSet<NSString *> *here = [NSMutableSet set];
    for (NSArray *entry in groups) if ([entry[3] isEqualToString:display]) [here addObject:entry[2]];
    NSMutableSet<NSString *> *moved = nil;
    if (last) {
        moved = [here mutableCopy];
        [moved minusSet:last];
        NSMutableSet *left = [last mutableCopy];
        [left minusSet:here];
        [moved unionSet:left];
    }
    last = here;
    NSArray<NSString *> *listed = DockOwnKeptApps();
    // A copy acts as its app's process too, but only the arrangement takes it away: made a process tile here, it would stay as a second icon.
    NSArray *copies = stateOf(dockBar)->copies.allValues;
    BOOL changed = NO;
    for (id tile in [tilesOf(dockBar) copy]) {
        if ([copies indexOfObjectIdenticalTo:tile] != NSNotFound) continue;
        NSString *bundle = bundleOf(tile);
        // An app of a zone is always seen to, wherever it is zoned; the others only as they join or leave a zone, so the user's own Keep and Remove stand.
        if (!bundle || (moved && ![moved containsObject:bundle] && ![zoned containsObject:bundle])) continue;
        // An app of a zone keeps its kept tile on every bar, also on a display it has no zone on (the arrangement keeps it out of that bar): every
        // bar makes its tiles from this list, and a tile that lasts while the app runs and after it ends is what a second bar has none of otherwise.
        BOOL wanted = [zoned containsObject:bundle] || [listed containsObject:bundle];
        if (isKind(tile, @"DOCKProcessTile") && wanted) {
            os_log_info(groupsLog(), "groups: %{public}@ kept in the Dock", bundle);
            ((void (*)(id, SEL, id, BOOL))objc_msgSend)(dockBar, keep, tile, NO);
        } else if (isKind(tile, @"DOCKFileTile") && !wanted && flag(tile, "actingAsProcess")) {
            os_log_info(groupsLog(), "groups: %{public}@ removed from the Dock", bundle);
            ((void (*)(id, SEL, id, BOOL))objc_msgSend)(dockBar, drop, tile, YES);
        } else continue;
        changed = YES;
    }
    if (changed) dispatch_async(dispatch_get_main_queue(), ^{ arrangeNow(); });
    return changed;
}

/// The line between two groups of the editor's buttons, and the room it has, in tiles.
static BOOL isSeparator(NSArray *button) { return [button[2] isEqualToString:@"|"]; }
static const double separatorUnits = 0.4;
/// How long the bar's tiles take to change places with the editor's.
static double editorTime(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? 0 : growTime; }
/// The pointer rests where one tile goes and another comes: no name until it moves.
static void quietNames(void) {
    CGEventRef pointer = CGEventCreate(NULL);
    if (!pointer) return;
    quietAt = CGEventGetLocation(pointer);
    CFRelease(pointer);
    setQuiet(YES);
}
/// Draws the editor's buttons at each of the next frames (`tries` at most) until every one has its tile's layer.
static void drawWhenStanding(PaneFlipBarGroups *state, int tries) {
    if (!state->editing || state->editorToolbars.count >= state->editorTiles.count || !tries) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 16 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (!state->editing) return;
        @try { drawLines(state); drawWhenStanding(state, tries - 1); } @catch (id exception) { os_log_error(groupsLog(), "groups: the editor's buttons threw %{public}@", exception); }
    });
}
/// The bar shows the layout editor's buttons, each on a tile of its own before the bar's last one, and nothing else.
static void arrangeEditor(PaneFlipBarGroups *state) {
    id bar = state->bar;
    BOOL enters = !state->editing, changed = enters;
    double time = state->turn == turnSizing ? editorTime() : 0;
    state->editing = YES;
    state->leaving = NO;
    if (!state->original) state->original = [tilesOf(bar) copy];   // a Dock that started while the editor is open
    NSMutableDictionary<NSNumber *, id> *mine = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array];
    for (NSArray *button in editorButtons) {
        id tile = spacerFor(state, button[0], NO);
        if (!tile) continue;
        objc_setAssociatedObject(tile, &unitsKey, isSeparator(button) ? @(separatorUnits) : @1, OBJC_ASSOCIATION_RETAIN);
        nameTile(tile, button[3]);
        mine[button[0]] = tile;
        [order addObject:tile];
    }
    for (NSNumber *code in state->editorTiles) if (!mine[code]) { removeTile(bar, state->editorTiles[code]); changed = YES; }
    state->editorTiles = mine;
    @synchronized (state) { for (id tile in order) [state->allowed addObject:tile]; }
    for (id tile in [tilesOf(bar) copy]) {
        if ([order indexOfObjectIdenticalTo:tile] != NSNotFound) continue;
        // One the Dock puts in meanwhile is not seen at all.
        if (!shrunk(tile)) { resize(tile, NO, enters ? time : 0); changed = YES; }
        lookAtDot(tile);
    }
    id next = tailOf(state);
    for (id tile in order.reverseObjectEnumerator) {
        NSArray *live = tilesOf(bar);
        if ([live indexOfObjectIdenticalTo:tile] == NSNotFound) {
            NSUInteger at = next ? [live indexOfObjectIdenticalTo:next] : NSNotFound;
            showTile(tile, YES);
            setMark(tile, "_updateDirect", YES);
            ((void (*)(id, SEL, id, long long, id))objc_msgSend)(bar, sel_registerName("insertTile:atIndex:forReason:"), tile, (long long)(at == NSNotFound ? live.count : at), reason);
            resize(tile, NO, 0);   // from nothing, not from a tenth: the bar's width starts where it is
            resize(tile, YES, time);
            changed = YES;
        } else if (shrunk(tile)) { resize(tile, YES, time); changed = YES; }
        next = tile;
    }
    if (changed) { layOut(bar, nil); wake(bar); }
    drawLines(state);
    // The Dock puts a new tile's layer into the bar in its own time, and only then can a button stand over it.
    if (changed) drawWhenStanding(state, 40);
}
static void removeEditorToolbars(PaneFlipBarGroups *state);
/// Takes the editor's tiles and buttons out of the bar.
static void endEditor(PaneFlipBarGroups *state) {
    if (!state->editing && !state->leaving) return;
    state->editing = state->leaving = NO;
    removeEditorToolbars(state);
    for (id tile in state->editorTiles.allValues) removeTile(state->bar, tile);
    state->editorTiles = [NSMutableDictionary dictionary];
    for (id tile in [tilesOf(state->bar) copy]) lookAtDot(tile);
    // The Dock's own lines (a second bar shows none).
    if (state->bar == dockBar) showFloorLines(state);
}
/// The editor has closed: the bar's own tiles grow again as the editor's shrink.
static void leaveEditor(PaneFlipBarGroups *state) {
    id bar = state->bar;
    double time = editorTime();
    state->editing = NO;
    state->leaving = YES;
    for (id tile in [tilesOf(bar) copy]) resize(tile, [state->editorTiles.allValues indexOfObjectIdenticalTo:tile] == NSNotFound, time);
    layOut(bar, nil);
    wake(bar);
}
/// How long the items of a bar take to fade out or in, in milliseconds.
static double itemFade(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? 0 : 180; }
/// Keeps a layer out of sight until `fadeItems` shows it, whatever the Dock sets or animates on it meanwhile.
static void hold(CALayer *layer) {
    CABasicAnimation *hidden = [CABasicAnimation animationWithKeyPath:@"hidden"];
    hidden.fromValue = hidden.toValue = @YES;
    hidden.duration = HUGE_VALF;
    [layer addAnimation:hidden forKey:holdKey];
}
/// Fades what stands in the bar, all but its glass, out or in from what is seen of it now, over the layers' own opacity.
static void fadeItems(PaneFlipBarGroups *state, BOOL seen, double time) {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (CALayer *layer in itemLayers(state)) {
        BOOL held = [layer animationForKey:holdKey] != nil, fading = [layer animationForKey:fadeKey] != nil;
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        // Nothing was seen of one that came while the items were out of sight.
        fade.fromValue = !held && fading ? @(layer.presentationLayer.opacity) : seen ? @0 : nil;
        fade.toValue = seen ? nil : @0;
        fade.duration = MAX(time / 1000, 0.001);
        fade.fillMode = kCAFillModeForwards;
        fade.removedOnCompletion = seen;
        [layer addAnimation:fade forKey:fadeKey];
        [layer removeAnimationForKey:holdKey];
    }
    [CATransaction commit];
}
/// Runs `step` when `time` is up, unless another step has begun by then.
static void nextStep(PaneFlipBarGroups *state, PaneFlipTurn turn, double time, void (^step)(void)) {
    state->turn = turn;
    int number = ++state->turns;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(time * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        if (state->turns != number) return;
        @try { step(); } @catch (id exception) { os_log_error(groupsLog(), "groups: the editor's change threw %{public}@", exception); }
    });
}
static BOOL wantsEditor(PaneFlipBarGroups *state) { return editorButtons && [displayOf(state->bar) isEqualToString:editorDisplay]; }
static void showItems(PaneFlipBarGroups *state) {
    fadeItems(state, YES, itemFade());
    nextStep(state, turnShowing, itemFade(), ^{ state->turn = turnDone; });
}
/// The bar takes the width of what it is to show, with nothing of it seen yet.
static void sizeBar(PaneFlipBarGroups *state) {
    // Not shorter with Reduce Motion: tiles resized at once are still slid to their places by the Dock, which is not to be seen.
    nextStep(state, turnSizing, growTime, ^{
        // Whatever goes wrong, the items come back in sight.
        @try { if (state->leaving) { endEditor(state); layOut(state->bar, nil); state->turn = turnDone; arrangeNow(); } }
        @finally { showItems(state); }
    });
    for (CALayer *layer in itemLayers(state)) hold(layer);
    if (wantsEditor(state)) arrangeEditor(state); else leaveEditor(state);
}
/// Brings the bar nearer to what it is to show; YES when that is all there is to arrange. Turned round in the middle, it goes back from where it is.
static BOOL turnBar(PaneFlipBarGroups *state) {
    BOOL wants = wantsEditor(state);
    if (wants != state->editing) {
        if (state->turn == turnSizing) sizeBar(state);
        else if (state->turn != turnHiding && !state->leaving) {
            quietNames();
            fadeItems(state, NO, itemFade());
            nextStep(state, turnHiding, itemFade(), ^{ sizeBar(state); });
        }
        return YES;
    }
    if (state->turn == turnHiding) showItems(state);
    if (wants) arrangeEditor(state);
    return wants || state->leaving;
}
static void arrange(PaneFlipBarGroups *state) {
    id bar = state->bar;
    if (turnBar(state)) return;
    if (state->failures >= 3) { setSpare(bar, 0); return; }
    if (bar == dockBar) {
        NSMutableSet<NSString *> *zoned = [NSMutableSet set];
        for (NSArray *entry in groups) if (![entry[2] isEqualToString:@"-"]) [zoned addObject:entry[2]];
        DockOwnKeptOpen(YES);
        DockOwnZonedNow(zoned);
        if (keepZonedApps(zoned)) return;
        NSMutableArray<NSString *> *kept = [DockOwnKeptApps() mutableCopy];
        [kept removeObjectsInArray:zoned.allObjects];
        userKept = kept;
    }
    NSArray *before = [tilesOf(bar) copy];
    if (!state->original) state->original = before;
    freeFinder(state, YES);
    NSArray *wanted = wantedOrder(state, before);
    if (wanted && state->bar != dockBar) {
        NSHashTable *allowed = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
        for (id tile in wanted) [allowed addObject:tile];
        @synchronized (state) { state->allowed = allowed; }
    }
    if (!wanted || standsAs(bar, wanted)) { layOut(bar, before); drawLines(state); return; }
    // These buttons move with the tiles, from under the pointer: the look at it below lights the one it is on then.
    unhoverClosed(state);
    placeTiles(bar, wanted);
    layOut(bar, before);
    drawLines(state);
    // Into PaneFlip's list (the call does nothing for a second bar, or without the redirection).
    if (bar == dockBar) send0(bar, "makeDirty");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 700 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ @try { drawLines(state); syncToolbarHover(); } @catch (id exception) {} });   // a clicked button may have moved from under the pointer
    if (!standsAs(bar, wanted)) {
        state->failures++;
        os_log_info(groupsLog(), "groups: the tiles did not stand as wanted (%d)", state->failures);
    }
}

/// The Settings window: "1" while it is open, "0" after.
static void readSettings(void) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/settings"];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    settingsOpen = text.integerValue != 0;
}

/// The editor file: its buttons while the layout editor is open (DockEditorButtons.h).
static void readEditor(void) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/editor"], *display = nil;
    editorButtons = DockEditorButtons([NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil], &display);
    editorDisplay = display;
}

/// The groups file: one line per icon, "display zone copy hidden label bundleID".
static void readGroups(void) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/groups"];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    NSMutableArray *read = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray *words = [line componentsSeparatedByString:@" "];
        if (words.count != 6 || ![words[5] length]) continue;
        [read addObject:@[@([words[1] integerValue]), @([words[2] integerValue] != 0), words[5], words[0], words[4], @([words[3] integerValue] != 0)]];
    }
    // With another number of zones the places in `opened` are other zones'.
    BOOL others = ![read.lastObject[0] isEqual:groups.lastObject[0]];
    groups = read;
    for (PaneFlipBarGroups *state in states) {
        state->failures = 0;
        if (others) { [state->opened removeAllObjects]; state->clicked = nil; }
    }
}

/// The lights file: "accent r g b r g b" for the dark and the light Dock, "move seconds", then "zone visible focused from to column" per zone (the part in view as fractions of its width).
static void readLights(void) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/lights"];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    NSMutableDictionary<NSNumber *, NSNumber *> *read = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSArray<NSNumber *> *> *spans = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSNumber *> *columns = [NSMutableDictionary dictionary];
    NSArray<NSNumber *> *dark = nil, *light = nil;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray *words = [line componentsSeparatedByString:@" "];
        if (words.count == 7 && [words[0] isEqualToString:@"accent"]) {
            dark = @[@([words[1] doubleValue]), @([words[2] doubleValue]), @([words[3] doubleValue])];
            light = @[@([words[4] doubleValue]), @([words[5] doubleValue]), @([words[6] doubleValue])];
        } else if (words.count == 2 && [words[0] isEqualToString:@"move"]) {
            moveTime = MIN(MAX([words[1] doubleValue], 0), 1);
        } else if (words.count == 6 && [words[0] length]) {
            NSInteger zone = [words[0] integerValue];
            if (zone <= 0) continue;
            read[@(zone)] = @([words[1] integerValue] | ([words[2] integerValue] << 1));
            spans[@(zone)] = @[@(MIN(MAX([words[3] doubleValue], 0), 1)), @(MIN(MAX([words[4] doubleValue], 0), 1))];
            columns[@(zone)] = @([words[5] integerValue]);
        }
    }
    lightSpans = spans;
    lightColumns = columns;
    lights = read;
    accentDark = dark;
    accentLight = light;
}

/// The app has ended and the Dock is going: nothing is arranged (laying a second bar out again would bring it back from where it slid to).
static BOOL goodbye;
/// Whether the bars are left as they are for now.
static BOOL busy(void) { return dragging || goodbye || held(); }
/// The Dock looks in each bar for the icon of an app that starts and makes it jump; with none there it puts a new one at the end of the apps. The icon of a zone's app stands in its zone before that.
static void (*oldLaunch)(id, SEL, int, id);
static void launch(id self, SEL _cmd, int kind, id app) {
    PaneFlipBarGroups *state = stateOf(self);
    NSString *bundle = app[@"CFBundleIdentifier"];
    // Another type of app gets no icon from the Dock.
    if (bundle && [app[@"ApplicationType"] isEqual:@"Foreground"]) {
        if (!starting) starting = [NSCountedSet set];
        [starting addObject:bundle];
        if (state && hiddenIn(state->shown, bundle) && !busy()) {
            @try { arrange(state); } @catch (id exception) { os_log_error(groupsLog(), "groups: launch threw %{public}@", exception); }
        }
        // A second bar's running dot comes with an arrangement, and nothing else brings one for an app that macOS takes back from the background.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, dockDone), dispatch_get_main_queue(), ^{ [starting removeObject:bundle]; arrangeFor(bundle); });
    }
    oldLaunch(self, _cmd, kind, app);
}
/// The Dock is told here of an app that ends and of one that macOS puts in the background, which nothing else announces: its icon leaves its zone.
static void (*oldGone)(id, SEL, int, id, id);
static void gone(id self, SEL _cmd, int kind, id app, id asn) {
    oldGone(self, _cmd, kind, app, asn);
    // Not at once: the Dock takes the running dot away in the next moments, and only from an icon that is in the bar.
    NSString *bundle = app[@"CFBundleIdentifier"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, dockDone), dispatch_get_main_queue(), ^{ arrangeFor(bundle); });
}

/// The user makes the icons larger or smaller: the bars may fit their displays no more, or again.
static void (*oldDesiredSize)(id, SEL, float);
static void desiredSize(id self, SEL _cmd, float size) {
    float before = [[self valueForKey:@"desiredTileSize"] floatValue];
    // While the user drags the size the icons stay (`held`): they grow no further than the bar has room.
    if (size != before) setSpare(self, 0);
    oldDesiredSize(self, _cmd, size);
    static BOOL waiting;
    if (size == before || waiting) return;
    waiting = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ waiting = NO; arrangeNow(); });
}
/// The Dock's layout of a bar, on its animation thread: `setTileSize:` with the size the user chose, then `setBarWidth:` with the bar and two tiles more, which it compares with the display and
/// makes the icons smaller by. Only that one width is changed (`DockWidthToFit`); the bar's real one is set after it.
static void (*oldTileSize)(id, SEL, float);
static void (*oldBarWidth)(id, SEL, float);
static __thread const void *measured;
static __thread float measuredTile;
static void tileSize(id self, SEL _cmd, float size) {
    measured = (__bridge const void *)self;
    measuredTile = size;
    oldTileSize(self, _cmd, size);
}
static void barWidth(id self, SEL _cmd, float width) {
    // Nothing goes while an icon is dragged, or once the app has ended.
    if (measured == (__bridge const void *)self)
        width = DockWidthToFit(width, measuredTile, roomOf(self), dragging || goodbye ? 0 : [objc_getAssociatedObject(self, &spareKey) doubleValue]);
    measured = NULL;
    oldBarWidth(self, _cmd, width);
}
/// The Dock has put a tile in or taken one out by itself (a window is minimized or comes back, an app without a zone starts or ends): the bar may fit its display no more, or again.
/// Not at once: the Dock is let do its part first.
static void tilesChanged(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static BOOL waiting;
        if (waiting) return;
        waiting = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, dockDone), dispatch_get_main_queue(), ^{ waiting = NO; arrangeNow(); });
    });
}
static void (*oldRemove)(id, SEL, id, id);
static void removed(id self, SEL _cmd, id tile, id why) {
    oldRemove(self, _cmd, tile, why);
    tilesChanged();
}
static void addState(id bar) {
    if (!oldBarWidth) {
        Method size = class_getInstanceMethod(object_getClass(bar), sel_registerName("setTileSize:")), width = class_getInstanceMethod(object_getClass(bar), sel_registerName("setBarWidth:"));
        if (size && width && !strcmp(method_getTypeEncoding(size), "v20@0:8f16") && !strcmp(method_getTypeEncoding(width), "v20@0:8f16")) {
            oldBarWidth = (void *)method_setImplementation(width, (IMP)barWidth);
            oldTileSize = (void *)method_setImplementation(size, (IMP)tileSize);
        } else os_log_error(groupsLog(), "groups: the Dock's layout is not as expected, its height changes for a moment when it is too wide");
    }
    if (!oldRemove) {
        Method method = class_getInstanceMethod(object_getClass(bar), sel_registerName("removeTilesIdenticalTo:forReason:"));
        if (method && !strcmp(method_getTypeEncoding(method), "v32@0:8@16@24")) oldRemove = (void *)method_setImplementation(method, (IMP)removed);
        else os_log_error(groupsLog(), "groups: a tile that goes is not heard of, hidden icons come back later");
    }
    if (!oldDesiredSize) {
        Method method = class_getInstanceMethod(object_getClass(bar), sel_registerName("setDesiredTileSize:"));
        if (method && !strcmp(method_getTypeEncoding(method), "v20@0:8f16")) oldDesiredSize = (void *)method_setImplementation(method, (IMP)desiredSize);
    }
    if (!oldLaunch) {
        Method method = class_getInstanceMethod(object_getClass(bar), sel_registerName("_handleLaunchNotification:data:"));
        if (method && !strcmp(method_getTypeEncoding(method), "v28@0:8i16@20")) oldLaunch = (void *)method_setImplementation(method, (IMP)launch);
        else os_log_error(groupsLog(), "groups: the launch of an app is not as expected, its icon comes in at the end of the bar");
    }
    if (!oldGone) {
        Method method = class_getInstanceMethod(object_getClass(bar), sel_registerName("_handleDeathNotification:data:asn:"));
        if (method && !strcmp(method_getTypeEncoding(method), "v36@0:8i16@20@28")) oldGone = (void *)method_setImplementation(method, (IMP)gone);
        else os_log_error(groupsLog(), "groups: the end of an app is not as expected, its icon stays in its zone for a moment");
    }
    if (!oldDrop) {
        Method method = class_getInstanceMethod(object_getClass(bar), sel_registerName("handleDockEventDropInternal:tile:oldPos:context:"));
        if (method && !strcmp(method_getTypeEncoding(method), "v52@0:8{FloatRect=ffff}16@32I40^{?=BI}44")) oldDrop = (void *)method_setImplementation(method, (IMP)drop);
    }
    if (!oldDragWindow) {
        // macOS 27.0's takes no press: `dragWindow` then hands on what happens to be in its two registers, which nothing reads.
        Method made = class_getInstanceMethod(objc_getClass("TileDragWindow"), sel_registerName("initWithFrame:tile:display:press:"))
            ?: class_getInstanceMethod(objc_getClass("TileDragWindow"), sel_registerName("initWithFrame:tile:display:"));
        Method text = class_getInstanceMethod(CATextLayer.class, @selector(setString:));
        const char *types = made ? method_getTypeEncoding(made) : "";
        if (text && (!strcmp(types, "@80@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48@56{DOCKTilePress=dd}64") || !strcmp(types, "@64@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48@56"))) {
            oldSetString = (void *)method_setImplementation(text, (IMP)setString);
            oldDragWindow = (void *)method_setImplementation(made, (IMP)dragWindow);
        }
    }
    if (!oldDragLeave) {
        Method enter = class_getInstanceMethod(object_getClass(bar), sel_registerName("handleDockEventDragEnter:"));
        Method leave = class_getInstanceMethod(object_getClass(bar), sel_registerName("handleDockEventDragLeave:"));
        if (enter && leave) {
            oldDragEnter = (void *)method_setImplementation(enter, (IMP)dragEnter);
            oldDragLeave = (void *)method_setImplementation(leave, (IMP)dragLeave);
        }
    }
    if (!oldInserting) {
        Method method = class_getInstanceMethod(object_getClass(bar), sel_registerName("setInserting:"));
        if (method) oldInserting = (void *)method_setImplementation(method, (IMP)setInserting);
    }
    if (!oldIsInserting) {
        Method method = class_getInstanceMethod(object_getClass(bar), sel_registerName("inserting"));
        if (method && !strcmp(method_getTypeEncoding(method), "B16@0:8")) oldIsInserting = (void *)method_setImplementation(method, (IMP)isInserting);
        else os_log_error(groupsLog(), "groups: inserting is not as expected, a place opens left of the first zone");
    }
    if (!oldInsert) {
        Method method = class_getInstanceMethod(object_getClass(bar), sel_registerName("insertTile:atIndex:forReason:"));
        if (method) oldInsert = (void *)method_setImplementation(method, (IMP)insert);
    }
    if (!oldAnySqueeze) {
        Method method = class_getInstanceMethod(object_getClass(bar), sel_registerName("setAnySqueeze:"));
        if (method && !strcmp(method_getTypeEncoding(method), "v20@0:8B16")) oldAnySqueeze = (void *)method_setImplementation(method, (IMP)anySqueeze);
        else os_log_error(groupsLog(), "groups: setAnySqueeze: is not as expected, empty zones open a second place");
    }
    if (bar != dockBar && !oldUpdate) {
        Method method = class_getInstanceMethod(object_getClass(bar), sel_registerName("updateWithContext:showDockWindow:transaction:"));
        if (method) oldUpdate = (void *)method_setImplementation(method, (IMP)update);
    }
    watchTileMenus();
    for (PaneFlipBarGroups *state in states) if (state->bar == bar) return;
    PaneFlipBarGroups *state = [PaneFlipBarGroups new];
    state->bar = bar;
    state->copies = [NSMutableDictionary dictionary];
    state->hidden = [NSMutableDictionary dictionary];
    state->made = [NSMutableDictionary dictionary];
    state->closed = [NSMutableDictionary dictionary];
    state->opened = [NSMutableSet set];
    state->closedButtons = [NSMutableDictionary dictionary];
    state->editorToolbars = [NSMutableDictionary dictionary];
    state->editorTiles = [NSMutableDictionary dictionary];   // never nil: a look for a tile in nil finds it at 0
    state->spacers = [NSMutableArray array];
    state->numbers = [NSMutableArray array];
    state->zones = [NSMutableArray array];
    state->rooms = [NSMutableArray array];
    state->tilesMade = [NSMutableDictionary dictionary];
    state->veiled = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    [states addObject:state];
}

static BOOL inABar(id tile) {
    for (PaneFlipBarGroups *state in states) if ([tilesOf(state->bar) indexOfObjectIdenticalTo:tile] != NSNotFound) return YES;
    return NO;
}
static void arrangeNow(void) {
    // While the empty zones' heads stand, the end of the drag arranges.
    if (dragging || goodbye) return;
    if (!held()) land();
    if (busy()) {
        static BOOL waiting;
        if (!waiting) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ waiting = NO; arrangeNow(); });
        waiting = YES;
        return;
    }
    @try {
        id bar = findDockBar();
        // Not there yet is looked for again; not as expected is final, and the app does not run in part.
        if (!bar) { if (checked) notify_post("dev.paneflip.dockPayload.failed"); return; }
        // Always: the PaneFlip button stands in every bar, with zones or without.
        if (!(DockBarsStopSaving(barAt, writeGateAt) && DockOwnKeptRedirect())) { notify_post("dev.paneflip.dockPayload.failed"); return; }
        addState(bar);
        for (id second in DockSecondBars(barAt, writeGateAt)) addState(second);
    } @catch (id exception) { os_log_error(groupsLog(), "groups: bars threw %{public}@", exception); }
    for (PaneFlipBarGroups *state in states) {
        @try { arrange(state); markRunning(state->bar); giveFinderDot(state->bar); }
        @catch (id exception) { os_log_error(groupsLog(), "groups: threw %{public}@", exception); state->failures = 3; }
    }
    syncToolbarHover();
    // The Dock brings the tile in from where it last stood: it is seen once it is in its place.
    // An arrangement can come before the one that puts the tile in: it is waited for.
    id tile = landed;
    if (!tile || !inABar(tile)) return;
    landed = nil;
    showTile(tile, NO);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (inABar(tile)) showTile(tile, YES); });
}

static CALayer *layerOfTile(id tile) {
    for (Class c = object_getClass(tile); c; c = class_getSuperclass(c)) {
        unsigned n = 0;
        Ivar *ivars = class_copyIvarList(c, &n);
        for (unsigned i = 0; i < n; i++) {
            const char *type = ivar_getTypeEncoding(ivars[i]);
            if (type && strstr(type, "DOCKTileLayer")) { id layer = object_getIvar(tile, ivars[i]); free(ivars); return layer; }
        }
        free(ivars);
    }
    return nil;
}

/// Pixels per point of a bar's display: the Dock's layers say 1 on every display, so each layer of ours is given the real one (`contentsScale`) and put on whole pixels with it.
static CGFloat scaleOfBar(id bar) {
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode([[bar valueForKeyPath:@"display.identifier"] unsignedIntValue]);
    CGFloat scale = mode && CGDisplayModeGetWidth(mode) ? (CGFloat)CGDisplayModeGetPixelWidth(mode) / CGDisplayModeGetWidth(mode) : 1;
    if (mode) CGDisplayModeRelease(mode);
    return scale;
}
/// A size of a layer centred on a point: even, so that its edges stand on the pixels when its centre does.
static CGFloat evenPoints(CGFloat value) { return 2 * round(value / 2); }
/// The layer the window draws: the Dock's own layers may stand between a bar's floor and it, and only there is a point a pixel of the display.
static CALayer *rootOf(CALayer *layer) { while (layer.superlayer) layer = layer.superlayer; return layer; }
/// A point of the floor moved to the nearest whole pixel of the screen (counted on the root layer, which stands on the display's pixels).
static CGPoint snapped(CALayer *floor, CGPoint point, CGFloat scale) {
    CALayer *root = rootOf(floor);
    CGPoint onRoot = [floor convertPoint:point toLayer:root];
    return [root convertPoint:CGPointMake(round(onRoot.x * scale) / scale, round(onRoot.y * scale) / scale) toLayer:floor];
}
/// The bar's glass, its visible background: the topmost layer of the floor as wide as the floor and as tall as the bar (a line or a button is neither; a larger glow lies under it); nil when the floor has none yet.
static CALayer *glassOf(CALayer *floor) {
    CALayer *found = nil;
    for (CALayer *layer in [floor.sublayers copy]) {
        CGRect frame = layer.frame;
        if (frame.size.width < CGRectGetWidth(floor.bounds) * 0.8 || frame.size.height < CGRectGetHeight(floor.bounds) * 0.7 || !CGRectIntersectsRect(frame, floor.bounds)) continue;
        found = layer;
    }
    return found;
}
/// The size of a zone's button and where its bottom stands, from the Dock's line, in a floor whose tiles are `unit` points wide: as wide as the gaps leave, as high as fits between the bottom of the icon's
/// picture and the number moved up (its digits end 0.97 of the font's size under the text's top). The PaneFlip button has the same height.
static CGSize zoneButtonSize(CALayer *template, CGFloat unit, CGFloat *bottom) {
    CGFloat fontSize = round(template.bounds.size.height * 0.3), wide = evenPoints(unit * (headUnits - 0.38));
    *bottom = ceil(CGRectGetMidY(template.frame) - unit * 0.37);
    return CGSizeMake(wide, evenPoints(MIN(wide, floor(CGRectGetMaxY(template.frame) - fontSize * 0.97 - round(fontSize * 0.15) - *bottom))));
}
/// How high a zone's button is in the place it stands in: the risen number has the tops of its digits on the icon's picture top (`risenCentre`), and the button ends under the digits' bottoms (a cap height lower), as far from them as before.
static CGFloat zoneButtonHeight(CALayer *template, CGFloat unit, CGSize size, CGFloat bottom) {
    CGFloat fontSize = round(template.bounds.size.height * 0.3);
    NSFont *digits = [NSFont systemFontOfSize:fontSize weight:NSFontWeightSemibold];
    CGFloat ends = CGRectGetMidY(template.frame) + unit * 0.37 - digits.capHeight - round(fontSize * 0.15);
    return MIN(size.height, evenPoints(floor(ends - bottom)));
}
static char lookKey;
static CGColorRef colour(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat parts[4] = {red, green, blue, alpha};
    CGColorRef made = space ? CGColorCreate(space, parts) : NULL;
    if (space) CGColorSpaceRelease(space);
    return made;
}
/// The band of the zones in view: white in a dark Dock, black in a light one.
static CGColorRef bandColour(BOOL dark, CGFloat alpha) CF_RETURNS_RETAINED {
    return CGColorCreateGenericGray(dark ? 1 : 0, alpha);
}
static char symbolKey;
/// The symbol of a button, drawn at the screen's own pixels: a bitmap as many pixels wide as the symbol's layer is on the screen, the glyph on whole pixels in it, shown one pixel to one pixel
/// (`contentsScale`). Made again only when the name, the size or the look changes. `height`: how high a chevron's drawn part is, 0 for a symbol that fills its button.
static void dressSymbol(CALayer *button, NSString *name, CGFloat height, CGFloat scale, BOOL dark) {
    CALayer *symbol = button.sublayers.firstObject;
    // A chevron's picture is 1.2 times as high as what is drawn in it.
    long fit = 2 * lround((height ? height * 1.2 : MIN(button.bounds.size.width, button.bounds.size.height) * 0.68) * scale / 2);
    NSString *key = [NSString stringWithFormat:@"%@ %ld %d", name, fit, dark];
    if (!symbol || fit < 2 || [objc_getAssociatedObject(symbol, &symbolKey) isEqual:key]) return;
    NSImage *base = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil], *image = nil;
    CGImageRef glyph = NULL;
    CGFloat points = fit;
    for (int pass = 0; pass < 2 && base; pass++) {
        NSImageSymbolConfiguration *look = [[NSImageSymbolConfiguration configurationWithPointSize:points weight:height ? NSFontWeightSemibold : NSFontWeightMedium]
            configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[[NSColor colorWithWhite:dark ? 1 : 0 alpha:0.8]]]];
        image = [base imageWithSymbolConfiguration:look];
        NSRect rect = NSMakeRect(0, 0, image.size.width, image.size.height);
        glyph = [image CGImageForProposedRect:&rect context:nil hints:nil];
        CGFloat biggest = glyph ? MAX(CGImageGetWidth(glyph), CGImageGetHeight(glyph)) : 0;
        if (!biggest || biggest <= fit) break;
        points = points * fit / biggest;
    }
    if (!glyph) return;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, fit, fit, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return;
    CGFloat wide = CGImageGetWidth(glyph), high = CGImageGetHeight(glyph);
    CGContextDrawImage(context, CGRectMake(floor((fit - wide) / 2), floor((fit - high) / 2), wide, high), glyph);
    CGImageRef canvas = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    symbol.contentsScale = scale;
    symbol.contentsGravity = kCAGravityCenter;
    symbol.contents = (__bridge id)canvas;
    symbol.bounds = CGRectMake(0, 0, fit / scale, fit / scale);
    symbol.position = CGPointMake(button.bounds.size.width / 2, button.bounds.size.height / 2);
    [CATransaction commit];
    CGImageRelease(canvas);
    objc_setAssociatedObject(symbol, &symbolKey, key, OBJC_ASSOCIATION_RETAIN);
}

static char iconKey;
/// The gear of the end button as a mask, made once: the system symbol drawn large and trimmed to its visible pixels, so it is as high as the app's icon.
static CGImageRef gearIcon(void) {
    NSImage *base = [NSImage imageWithSystemSymbolName:@"gearshape.fill" accessibilityDescription:nil];
    NSImage *image = [base imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:256 weight:NSFontWeightMedium]];
    if (!image) return NULL;
    NSRect rect = NSMakeRect(0, 0, image.size.width, image.size.height);
    CGImageRef glyph = [image CGImageForProposedRect:&rect context:nil hints:nil];
    if (!glyph) return NULL;
    size_t width = CGImageGetWidth(glyph), height = CGImageGetHeight(glyph);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return NULL;
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), glyph);
    CGImageRef drawn = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    if (!drawn) return NULL;
    // Its pixels, from the drawn image: row 0 is the picture's top, as CGImageCreateWithImageInRect counts.
    CGDataProviderRef provider = CGImageGetDataProvider(drawn);
    CFDataRef data = provider ? CGDataProviderCopyData(provider) : NULL;
    const unsigned char *bytes = data ? CFDataGetBytePtr(data) : NULL;
    size_t stride = CGImageGetBytesPerRow(drawn), minX = width, minY = height, maxX = 0, maxY = 0;
    for (size_t y = 0; bytes && y < height; y++)
        for (size_t x = 0; x < width; x++)
            if (bytes[y * stride + x * 4 + 3] > 16) { minX = MIN(minX, x); maxX = MAX(maxX, x); minY = MIN(minY, y); maxY = MAX(maxY, y); }
    if (data) CFRelease(data);
    CGImageRelease(drawn);
    if (maxX < minX || maxY < minY) return NULL;
    return CGImageCreateWithImageInRect(glyph, CGRectMake(minX, minY, maxX - minX + 1, maxY - minY + 1));
}
/// The button's icon as a mask, read once: the app's icon (written to the Dock's folder as a template image) at the start, the gear at the end.
static CGImageRef toolIcon(BOOL atEnd) {
    static CGImageRef mask, gear;
    static dispatch_once_t once, gearOnce;
    if (atEnd) {
        dispatch_once(&gearOnce, ^{ gear = gearIcon(); });
        return gear;
    }
    dispatch_once(&once, ^{
        NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/icon"];
        NSImage *image = [[NSImage alloc] initWithContentsOfFile:path];
        NSRect rect = NSMakeRect(0, 0, image.size.width, image.size.height);
        CGImageRef glyph = image ? [image CGImageForProposedRect:&rect context:nil hints:nil] : NULL;
        if (glyph) mask = CGImageRetain(glyph);
    });
    return mask;
}
/// The pixels of a button's icon at this size: as high as a symbol (`dressSymbol`), as wide as the icon's own picture.
static CGSize toolIconPixels(CGSize button, CGFloat scale, BOOL atEnd) {
    long fit = 2 * lround(MIN(button.width, button.height) * 0.68 * scale / 2);
    CGImageRef mask = fit >= 2 ? toolIcon(atEnd) : NULL;
    CGFloat aspect = mask && CGImageGetHeight(mask) ? (CGFloat)CGImageGetWidth(mask) / CGImageGetHeight(mask) : 1;
    return CGSizeMake(MAX(2, 2 * lround(fit * aspect / 2)), fit);   // even, as the frame is: an odd one stands half a pixel off its middle
}
/// The button's picture is its icon, drawn at the screen's own pixels like a symbol: a bitmap as many pixels wide as the layer is on the screen, the glyph on whole pixels in it,
/// shown one pixel to one pixel. It is tinted as the symbols are (white on a dark Dock, black on a light one). Made again only when the size or the look changes.
static void dressIcon(CALayer *button, CGFloat scale, BOOL dark, BOOL atEnd) {
    CALayer *symbol = button.sublayers.firstObject;
    CGSize pixels = toolIconPixels(button.bounds.size, scale, atEnd);
    long wide = (long)pixels.width, fit = (long)pixels.height;
    CGImageRef mask = wide >= 2 && fit >= 2 ? toolIcon(atEnd) : NULL;
    if (!symbol || !mask) return;
    NSString *key = [NSString stringWithFormat:@"icon %ld %ld %d", wide, fit, dark];
    if ([objc_getAssociatedObject(symbol, &iconKey) isEqual:key]) return;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, wide, fit, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return;
    CGContextSetGrayFillColor(context, dark ? 1 : 0, 0.8);
    CGContextFillRect(context, CGRectMake(0, 0, wide, fit));
    // The icon's alpha keeps the tint, its black or white being the menu bar's own. It comes from a much larger picture: a smooth scale keeps its edges clean.
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGContextSetBlendMode(context, kCGBlendModeDestinationIn);
    CGContextDrawImage(context, CGRectMake(0, 0, wide, fit), mask);   // the canvas has the icon's proportions (`toolIconPixels`)
    CGImageRef canvas = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    symbol.contentsScale = scale;
    symbol.contentsGravity = kCAGravityCenter;
    symbol.contents = (__bridge id)canvas;
    symbol.bounds = CGRectMake(0, 0, wide / scale, fit / scale);
    // Its left and bottom edges on whole pixels, whichever side is odd.
    CGFloat halfWidth = wide / scale / 2, halfHeight = fit / scale / 2;
    CGFloat left = round((button.bounds.size.width / 2 - halfWidth) * scale) / scale;
    CGFloat bottom = round((button.bounds.size.height / 2 - halfHeight) * scale) / scale;
    symbol.position = CGPointMake(left + halfWidth, bottom + halfHeight);
    [CATransaction commit];
    CGImageRelease(canvas);
    objc_setAssociatedObject(symbol, &iconKey, key, OBJC_ASSOCIATION_RETAIN);
}

/// The x of a button's line, in the floor's coordinates: 0.09 of a tile into the tile after it, as at every zone's head. Right of the PaneFlip button at the bar's start, left of the System Settings button at its end.
static CGFloat buttonLineX(CGRect frame, CGFloat unit, BOOL atEnd) {
    return atEnd ? CGRectGetMinX(frame) + unit * 0.09 : CGRectGetMaxX(frame) + unit * 0.09;
}

/// The Dock's separator line is a plain layer of its floor that the Dock dresses with one call, `setMaterialControl:appearance:` (control 2; appearance 1 on a light Dock, 0 on a dark one, from
/// `darkDock`), and sets again when the look changes. Ours are made and dressed with that same call, one for each spacer, standing in the floor like the Dock's own. They are placed whenever a spacer's tile,
/// the floor or the Dock's own line moves: the Dock moves the floor after the tiles in a frame of its animation, and its line last, so ours move in the frame its line does.
@interface PaneFlipLineFollower : NSObject
@property(nonatomic, strong) CALayer *template;
@property(nonatomic, strong) CALayer *floor;
/// Per spacer, its tile's layer and the line that belongs to it.
@property(nonatomic, strong) NSMutableArray<CALayer *> *tileLayers;
/// The layers of `tileLayers` watched now, each once: a layer watched twice is ended twice.
@property(nonatomic, strong) NSHashTable *observed;
@property(nonatomic, strong) NSMutableArray<CALayer *> *lines;
@property(nonatomic, strong) NSMutableArray<CATextLayer *> *texts;
/// One band for each run of zones in view, the first run first.
@property(nonatomic, strong) NSMutableArray<CALayer *> *runBands;
/// Per run, the first and last head of it.
@property(nonatomic, copy) NSArray<NSNumber *> *runStarts;
@property(nonatomic, copy) NSArray<NSNumber *> *runEnds;
/// The Dock's visible background in the floor's coordinates, read once per follow.
@property(nonatomic) CGRect barArea;
/// Holds the bands, clipped to the Dock's background shape; it stands under the first app tile.
@property(nonatomic, strong) CALayer *bandContainer;
/// Holds the bands inside `bandContainer`; a mask cuts a hole for Finder's icon, whose glass backing shows what is under it (a band would pale it).
@property(nonatomic, strong) CALayer *bandInner;
/// Finder's tile layer, watched like the heads: the hole follows it.
@property(nonatomic, strong) CALayer *holeTile;
/// The end button's tile layer, watched like the heads: the last band ends at its line.
@property(nonatomic, strong) CALayer *endTile;
/// The one band of the focused zone, above those of the zones in view.
@property(nonatomic, strong) CALayer *focusBand;
@property(nonatomic, copy) NSArray<NSString *> *numbers;
/// Per spacer, whether its line and number are out of sight.
@property(nonatomic, copy) NSArray<NSNumber *> *veils;
/// Per spacer, the place of the zone it heads (as in the groups file); 0 for the one without a number.
@property(nonatomic, copy) NSArray<NSNumber *> *zones;
/// The head under the pointer (its tile's layer), and the button that stands in place of its number meanwhile.
@property(nonatomic, strong) CALayer *hovered;
@property(nonatomic, strong) CALayer *button;
/// Pixels per point of the bar's display (the Dock's layers say 1 on every display).
@property(nonatomic) CGFloat textScale;
/// The Dock's look the layers are dressed for.
@property(nonatomic) BOOL dark;
- (void)follow:(NSArray<CALayer *> *)tiles numbers:(NSArray<NSString *> *)numbers veils:(NSArray<NSNumber *> *)veils;
- (void)dress;
- (void)lightsChanged;
- (BOOL)inView:(NSUInteger)index;
- (void)mergeRuns;
- (CGFloat)endXOf:(NSUInteger)index;
- (void)arrangeRunBands;
- (void)fitContainer;
- (NSRange)columnOf:(NSUInteger)head;
- (void)placeRunsAnimated:(BOOL)animated;
- (void)applyRun:(NSUInteger)index;
- (void)placeFocusAnimated:(BOOL)animated;
- (void)placeHole;
- (void)setHoleTile:(CALayer *)tile;
- (void)setEndTile:(CALayer *)tile;
- (NSInteger)zoneAt:(CGPoint)point tile:(CALayer **)tile;
- (void)hover:(CALayer *)tile pressed:(BOOL)pressed;
@end
@implementation PaneFlipLineFollower
static BOOL isLine(CALayer *layer) { return layer.bounds.size.width == 1 && layer.bounds.size.height > 20; }
/// The x of the boundary line before a head, in the floor's coordinates: the same measure `place:` uses.
- (CGFloat)lineXOf:(NSUInteger)index {
    // The animation thread can look between `follow:`'s new lists and the runs made from them.
    if (index >= self.tileLayers.count) return 0;
    CALayer *tile = self.tileLayers[index];
    if (!tile.superlayer) return 0;
    CGPoint middle = [tile.superlayer convertPoint:tile.position toLayer:self.floor];
    CGFloat width = [tile.superlayer convertRect:tile.frame toLayer:self.floor].size.width;
    return middle.x + width / headUnits * 0.09 - width / 2;
}

- (void)place:(NSUInteger)index {
    CALayer *tile = self.tileLayers[index], *line = self.lines[index];
    CGPoint middle = [tile.superlayer convertPoint:tile.position toLayer:self.floor];
    CALayer *root = rootOf(self.floor);
    // On a whole pixel of the screen, as the Dock's own line is: between two it is blurred over both.
    CGFloat scale = self.textScale;
    // Every head has a number (0: the tiles without a zone); after another group the line stands left of it.
    CGFloat width = [tile.superlayer convertRect:tile.frame toLayer:self.floor].size.width;
    // In tiles: the line stands 0.09 into the spacer and an icon's picture starts 0.11 past its tile's edge, so the picture before the line is 0.2 from it. The number and its button stand 0.2 from the line and from the picture after them.
    CGFloat tileWidth = width / headUnits, lineX = [self lineXOf:index];
    CGFloat dockLine = INFINITY;
    if ([self.numbers[index] isEqualToString:@"0"])
        for (CALayer *other in [self.floor.sublayers copy])
            if (isLine(other) && !other.hidden && other.opacity > 0 && [self.lines indexOfObjectIdenticalTo:other] == NSNotFound && other.position.x > lineX) dockLine = MIN(dockLine, other.position.x);
    middle.x = DockHeadCentre(lineX, tileWidth, dockLine);
    CATextLayer *text = self.texts[index];
    CGFloat fontSize = round(self.template.bounds.size.height * 0.3);
    CGFloat textWidth = fontSize * 2, textHeight = evenPoints(ceil(fontSize * 1.25));
    // A text layer draws its line from the top of its box: the baseline stands `ascender` under the top and the digits (as high as capitals) stand on it, so the middle of the digits is `ascender - capHeight / 2`
    // under the top, not half the box's height. The box is put so that this middle is on the icons' middle, where the PaneFlip button is centred.
    NSFont *font = [NSFont systemFontOfSize:fontSize weight:NSFontWeightSemibold];
    CGFloat digitsMiddle = font.ascender - font.capHeight / 2;
    // On whole pixels of the screen: text that starts between two is blurred.
    CGPoint corner = [self.floor convertPoint:CGPointMake(middle.x - textWidth / 2, CGRectGetMidY(self.template.frame) + digitsMiddle - textHeight) toLayer:root];
    corner = [root convertPoint:CGPointMake(round(corner.x * self.textScale) / self.textScale, round(corner.y * self.textScale) / self.textScale) toLayer:self.floor];
    CGPoint onRoot = [self.floor convertPoint:CGPointMake(lineX - 0.5, 0) toLayer:root];
    onRoot.x = round(onRoot.x * scale) / scale;
    // The tiles are animated by the Dock's own frames: ours go where they are at once, or each frame would start an animation of its own.
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    if (text.fontSize != fontSize) text.fontSize = fontSize;
    // Not the frame: under the pointer the number is moved up by its transform, which a frame would undo.
    text.bounds = CGRectMake(0, 0, textWidth, textHeight);
    text.position = CGPointMake(corner.x + textWidth / 2, corner.y + textHeight / 2);
    line.bounds = CGRectMake(0, 0, 1, self.template.bounds.size.height);
    line.position = CGPointMake([root convertPoint:onRoot toLayer:self.floor].x + 0.5, CGRectGetMidY(self.template.frame));
    [CATransaction commit];
    if (tile == self.hovered) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        // As wide as the gaps leave; as high as fits between the bottom of the icon's picture and the number moved up (its digits end 0.97 of the font's size under the text's top).
        CGFloat bottom;
        CGSize size = zoneButtonSize(self.template, tileWidth, &bottom);
        CGFloat wide = size.width, high = zoneButtonHeight(self.template, tileWidth, size, bottom), side = MIN(wide, high);
        self.button.bounds = CGRectMake(0, 0, wide, high);
        self.button.cornerRadius = side * 0.32;
        self.button.position = snapped(self.floor, CGPointMake(text.position.x, bottom + high / 2), scale);
        NSInteger zone = index < self.zones.count ? self.zones[index].integerValue : 0;
        dressSymbol(self.button, zone ? @"macwindow.on.rectangle" : @"square.grid.3x3.fill", 0, scale, self.dark);
        [CATransaction commit];
    }
}
/// Whether a head's zone is in view and the head is not veiled: it takes part in a run.
- (BOOL)inView:(NSUInteger)index {
    if (index >= self.zones.count || index >= self.veils.count) return NO;
    NSInteger bits = lights[@(self.zones[index].integerValue)].integerValue;
    return (bits & 1) && !self.veils[index].boolValue;
}
/// One rectangle for each run of zones in view: its first head and its last.
- (void)mergeRuns {
    NSUInteger count = self.tileLayers.count;
    BOOL shown[count ? count : 1];
    for (NSUInteger i = 0; i < count; i++) shown[i] = [self inView:i];
    NSMutableArray<NSNumber *> *starts = [NSMutableArray array], *ends = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; i++) {
        NSUInteger last = 0;
        if (!DockZoneRun(shown, count, i, &last)) continue;
        [starts addObject:@(i)];
        [ends addObject:@(last)];
    }
    @synchronized (self) { self.runStarts = starts; self.runEnds = ends; }
}
/// Where a head's group ends: the next head's line, or the end button's line where nothing follows. Without that line, the Dock's glass.
- (CGFloat)endXOf:(NSUInteger)index {
    if (index + 1 < self.tileLayers.count) return [self lineXOf:index + 1];
    CALayer *end = self.endTile;
    if (end.superlayer) {
        CGRect frame = [end.superlayer convertRect:end.frame toLayer:self.floor];
        return buttonLineX(frame, frame.size.width / tailUnits, YES);
    }
    return CGRectIsEmpty(self.barArea) ? [self lineXOf:index] : CGRectGetMaxX(self.barArea);
}
/// The band of the focused zone, one rectangle of its group, sharp, over that of the zones in view, in the app's accent.
- (void)placeFocusAnimated:(BOOL)animated {
    CALayer *band = self.focusBand;
    if (!band) return;
    NSUInteger at = NSNotFound;
    for (NSUInteger i = 0; i < self.zones.count && i < self.veils.count; i++)
        if ((lights[@(self.zones[i].integerValue)].integerValue & 2) && !self.veils[i].boolValue) { at = i; break; }
    NSArray<NSNumber *> *accent = self.dark ? accentDark : accentLight;
    BOOL show = at != NSNotFound && accent.count == 3;
    [CATransaction begin];
    if (animated && moveTime > 0.1 && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [CATransaction setAnimationDuration:moveTime];
        [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithControlPoints:0.215 :0.61 :0.355 :1]];
    } else [CATransaction setDisableActions:YES];
    if (show) {
        CGFloat scale = self.textScale;
        CGFloat x0 = snapped(self.floor, CGPointMake([self lineXOf:at] - 0.5, 0), scale).x;   // a line stands on a whole pixel from here, 1 pt wide: the band takes it whole
        CGFloat x1 = snapped(self.floor, CGPointMake([self endXOf:at] - 0.5, 0), scale).x + 1;
        CGRect area = self.barArea;
        CGRect rect = CGRectMake(x0, CGRectGetMinY(area), MAX(x1 - x0, 0), CGRectGetHeight(area));
        if (band.superlayer && band.superlayer != self.floor) rect = [self.floor convertRect:rect toLayer:band.superlayer];
        // A band that was out of sight is set in place before it fades in (a new one stands outside the Dock: it must not slide in).
        BOOL appearing = band.opacity == 0;
        if (appearing) { [CATransaction begin]; [CATransaction setDisableActions:YES]; }
        band.bounds = CGRectMake(0, 0, rect.size.width, rect.size.height);
        band.position = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
        band.cornerRadius = 0;
        NSString *key = [NSString stringWithFormat:@"focus %lu %d %@", (unsigned long)at, self.dark, accent];
        if (![objc_getAssociatedObject(band, &lookKey) isEqual:key]) {
            objc_setAssociatedObject(band, &lookKey, key, OBJC_ASSOCIATION_RETAIN);
            CGColorRef fill = colour(accent[0].doubleValue, accent[1].doubleValue, accent[2].doubleValue, 0.20);
            band.backgroundColor = fill;
            CGColorRelease(fill);
        }
        if (appearing) [CATransaction commit];
        band.opacity = 1;
    } else {
        band.opacity = 0;
    }
    [CATransaction commit];
}

/// A band's frame in the floor's coordinates, put in the band's own layer.
- (CGRect)bandRect:(CALayer *)band from:(CGFloat)start to:(CGFloat)end {
    CGFloat scale = self.textScale;
    // The lines at a band's borders are inside it: a line stands on the whole pixel from `edge - 0.5`, 1 pt wide.
    CGFloat x0 = snapped(self.floor, CGPointMake(start - 0.5, 0), scale).x, x1 = snapped(self.floor, CGPointMake(end - 0.5, 0), scale).x + 1;
    CGRect area = self.barArea;
    CGRect rect = CGRectMake(x0, CGRectGetMinY(area), MAX(x1 - x0, 0), CGRectGetHeight(area));
    if (band.superlayer && band.superlayer != self.floor) rect = [self.floor convertRect:rect toLayer:band.superlayer];
    return rect;
}
/// The heads of the column a head is in: zones one above the other have their groups side by side in the Dock, and what is in view of their column is a part of those groups together.
- (NSRange)columnOf:(NSUInteger)head {
    NSNumber *column = head < self.zones.count ? lightColumns[@(self.zones[head].integerValue)] : nil;
    NSUInteger first = head, last = head;
    if (column) {
        while (first > 0 && [lightColumns[@(self.zones[first - 1].integerValue)] isEqual:column]) first--;
        while (last + 1 < self.zones.count && [lightColumns[@(self.zones[last + 1].integerValue)] isEqual:column]) last++;
    }
    return NSMakeRange(first, last - first + 1);
}
/// The x of a run's edge in the floor: inside the groups of the column of its first (or last) zone, as far as that column is in view, so the edge moves with the scroll as the layout does.
- (CGFloat)edgeOfRun:(NSUInteger)run end:(BOOL)end {
    NSUInteger head = (end ? self.runEnds : self.runStarts)[run].unsignedIntegerValue;
    NSRange column = [self columnOf:head];
    CGFloat from = [self lineXOf:column.location], to = [self endXOf:NSMaxRange(column) - 1];
    NSArray<NSNumber *> *span = head < self.zones.count ? lightSpans[@(self.zones[head].integerValue)] : nil;
    CGFloat fraction = span.count == 2 ? span[end ? 1 : 0].doubleValue : (end ? 1 : 0);
    return from + (to - from) * fraction;
}
/// The bands of the zones in view, one per run: each layer keeps its place in the list, so a run that changes slides from where it was.
- (void)placeRunsAnimated:(BOOL)animated {
    [CATransaction begin];
    // The fingers' steps (a short move time) are set as they come; a glide or a focus change slides, with the scroll's own curve.
    if (animated && moveTime > 0.1 && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [CATransaction setAnimationDuration:moveTime];
        [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithControlPoints:0.215 :0.61 :0.355 :1]];
    } else [CATransaction setDisableActions:YES];
    // The layers stay for the whole scroll: one that has no run is faded out, and one that gets a run is set in place before it fades in.
    for (NSUInteger i = 0; i < self.runBands.count; i++) {
        CALayer *band = self.runBands[i];
        if (i >= self.runStarts.count) { band.opacity = 0; continue; }
        CGRect rect = [self bandRect:band from:[self edgeOfRun:i end:NO] to:[self edgeOfRun:i end:YES]];
        BOOL appearing = band.opacity == 0;
        if (appearing) { [CATransaction begin]; [CATransaction setDisableActions:YES]; }
        band.bounds = CGRectMake(0, 0, rect.size.width, rect.size.height);
        band.position = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
        band.cornerRadius = 0;
        [self applyRun:i];
        if (appearing) [CATransaction commit];
        band.opacity = 1;
    }
    [CATransaction commit];
}
/// A run band's colour, once per look.
- (void)applyRun:(NSUInteger)index {
    if (index >= self.runBands.count) return;
    CALayer *band = self.runBands[index];
    BOOL dark = self.dark;
    NSString *key = [NSString stringWithFormat:@"run %d", dark];
    if ([objc_getAssociatedObject(band, &lookKey) isEqual:key]) return;
    objc_setAssociatedObject(band, &lookKey, key, OBJC_ASSOCIATION_RETAIN);
    CGColorRef fill = bandColour(dark, 0.10);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    band.backgroundColor = fill;
    [CATransaction commit];
    CGColorRelease(fill);
}
/// Makes the bands stand just above the floor, so under every icon (the tiles' layers stand in the Dock's own order, not the icons': a dragged one comes last), in a container clipped to the Dock's visible background, the focus band above the others.
- (void)arrangeRunBands {
    if (!self.runBands) self.runBands = [NSMutableArray array];
    while (self.runBands.count < self.runStarts.count) {
        CALayer *band = [CALayer layer];
        band.cornerCurve = kCACornerCurveContinuous;
        band.opacity = 0;
        [self.runBands addObject:band];
    }
    if (!self.tileLayers.count) {
        [self.bandContainer removeFromSuperlayer];
        self.bandContainer = nil;
        self.bandInner = nil;
        [self.focusBand removeFromSuperlayer];
        self.focusBand = nil;
        return;
    }
    if (!self.bandContainer) {
        self.bandContainer = [CALayer layer];
        self.bandContainer.cornerCurve = kCACornerCurveContinuous;
        self.bandContainer.backgroundColor = NULL;
        self.bandContainer.masksToBounds = YES;
    }
    CALayer *container = self.bandContainer;
    CALayer *parent = self.floor.superlayer;
    if (container.superlayer != parent) [container removeFromSuperlayer];
    container.zPosition = self.floor.zPosition;
    [parent insertSublayer:container above:self.floor];
    if (!self.bandInner) {
        self.bandInner = [CALayer layer];
        self.bandInner.mask = [CAShapeLayer layer];
        ((CAShapeLayer *)self.bandInner.mask).fillRule = kCAFillRuleEvenOdd;
        ((CAShapeLayer *)self.bandInner.mask).fillColor = CGColorGetConstantColor(kCGColorBlack);
    }
    CALayer *inner = self.bandInner;
    if (inner.superlayer != container) [container addSublayer:inner];
    [self fitContainer];
    for (CALayer *band in self.runBands) if (band.superlayer != inner) [inner addSublayer:band];
    if (!self.focusBand) {
        self.focusBand = [CALayer layer];
        self.focusBand.cornerCurve = kCACornerCurveContinuous;
        self.focusBand.opacity = 0;
    }
    if (self.focusBand.superlayer != inner || inner.sublayers.lastObject != self.focusBand) [inner insertSublayer:self.focusBand atIndex:(unsigned)inner.sublayers.count];
    [self placeHole];
}
/// The container stands on the Dock's glass: the floor moves and grows while the Dock lays out and slides (a second bar's too), so this runs again whenever the floor changes.
- (void)fitContainer {
    CALayer *container = self.bandContainer, *parent = container.superlayer, *inner = self.bandInner;
    if (!parent || !inner) return;
    CALayer *background = glassOf(self.floor);
    CGRect area = background ? background.frame : CGRectZero;
    if (CGRectIsEmpty(area)) return;   // the floor has no glass yet: the container stays as it was
    self.barArea = area;
    CGRect frame = [self.floor convertRect:area toLayer:parent];
    // The Dock's own round ends: the glass is a shape layer with no corner radius to read; measured on screen it is a third of the bar's height (20 pt of 60), not the capsule's half.
    CGFloat radius = MIN(background.cornerRadius > 0 ? background.cornerRadius : CGRectGetHeight(frame) / 3, CGRectGetHeight(frame) / 2);
    if (CGRectEqualToRect(container.frame, frame) && container.cornerRadius == radius) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    container.frame = frame;
    container.cornerRadius = radius;
    inner.frame = container.bounds;
    inner.mask.frame = inner.bounds;
    [CATransaction commit];
    [self placeHole];
}
/// The mask of the bands: the whole container less Finder's icon (its art, a squircle inside the tile).
- (void)placeHole {
    CAShapeLayer *mask = (CAShapeLayer *)self.bandInner.mask;
    if (!mask) return;
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, self.bandInner.bounds);
    CALayer *tile = self.holeTile;
    if (tile.superlayer && !tile.hidden && tile.opacity > 0) {
        CGRect frame = [tile.superlayer convertRect:tile.frame toLayer:self.bandInner];
        CGFloat inset = frame.size.width * 0.11;
        CGRect art = CGRectInset(frame, inset, inset);
        CGPathAddRoundedRect(path, NULL, art, art.size.width * 0.225, art.size.width * 0.225);
    }
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    mask.path = path;
    [CATransaction commit];
    CGPathRelease(path);
}
- (void)setHoleTile:(CALayer *)tile {
    if (_holeTile == tile) return;
    for (NSString *key in @[@"position", @"bounds"]) {
        [_holeTile removeObserver:self forKeyPath:key];
        [tile addObserver:self forKeyPath:key options:0 context:NULL];
    }
    _holeTile = tile;
}
- (void)setEndTile:(CALayer *)tile {
    if (_endTile == tile) return;
    for (NSString *key in @[@"position", @"bounds"]) {
        [_endTile removeObserver:self forKeyPath:key];
        [tile addObserver:self forKeyPath:key options:0 context:NULL];
    }
    _endTile = tile;
}

/// The zone whose number is under a point of the bar's display, or `allZones` for the 0 before the tiles without a zone (x from its left edge, y up from its bottom edge); 0: none. The bar's window covers its display, and its
/// layers count from the display's bottom left corner; the root layer's own bounds are empty.
- (NSInteger)zoneAt:(CGPoint)point tile:(CALayer **)found {
    NSArray<CATextLayer *> *texts;
    NSArray<CALayer *> *tileLayers;
    NSArray<NSNumber *> *veils, *zones;
    CALayer *floor = self.floor;
    // Under the lock only the lists are taken: the layers are measured outside it (see follow:).
    @synchronized (self) {
        texts = [self.texts copy];
        tileLayers = [self.tileLayers copy];
        veils = self.veils;
        zones = self.zones;
    }
    CALayer *root = rootOf(floor);
    for (NSUInteger i = 0; i < texts.count; i++) {
        if (veils[i].boolValue) continue;
        CATextLayer *label = texts[i];
        CGRect text = [floor convertRect:CGRectMake(label.position.x - label.bounds.size.width / 2, label.position.y - label.bounds.size.height / 2, label.bounds.size.width, label.bounds.size.height) toLayer:root], tile = [tileLayers[i].superlayer convertRect:tileLayers[i].frame toLayer:root];
        // As high as the line, for the number and the button under it; a little wider than the spacer, for the line at its edge.
        CGFloat reach = MAX(self.template.bounds.size.height, tile.size.width) / 2;
        if (fabs(point.x - CGRectGetMidX(text)) > tile.size.width / 2 + 3 || fabs(point.y - CGRectGetMidY(text)) > reach) continue;
        *found = tileLayers[i];
        return zones[i].integerValue ?: allZones;
    }
    return 0;
}
/// Where the middle of a number's box stands while the number is risen: the tops of its digits (a cap height over the baseline, which is `ascender` under the box's top) on the top of the icon's picture, 0.37 of a tile
/// over the Dock line's middle (as the buttons are measured), not the box's top on the Dock line's top, which put the digits above the picture.
- (CGFloat)risenCentre:(CATextLayer *)text tile:(CALayer *)tile {
    CGFloat unit = [tile.superlayer convertRect:tile.frame toLayer:self.floor].size.width / headUnits;
    NSFont *font = [NSFont systemFontOfSize:text.fontSize weight:NSFontWeightSemibold];
    return CGRectGetMidY(self.template.frame) + unit * 0.37 + font.ascender - font.capHeight - text.bounds.size.height / 2;
}
/// Under the pointer a number moves up to the icon's top with the button that opens its Mission Control under it; back when the pointer leaves (`tile` nil).
- (void)hover:(CALayer *)tile pressed:(BOOL)pressed {
    NSTimeInterval time = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? 0 : 0.22;
    CALayer *old = nil, *button = nil;
    CATextLayer *text = nil;
    NSUInteger was = NSNotFound, at = NSNotFound;
    BOOL moved = NO, made = NO;
    // Under the lock only what the animation thread reads changes; the layers are touched outside it (see follow:).
    @synchronized (self) {
        was = self.hovered ? [self.tileLayers indexOfObjectIdenticalTo:self.hovered] : NSNotFound;
        if (tile != self.hovered) {
            old = self.button;
            self.button = nil;
            self.hovered = tile;
            moved = YES;
        }
        at = tile ? [self.tileLayers indexOfObjectIdenticalTo:tile] : NSNotFound;
        if (at != NSNotFound) {
            text = self.texts[at];
            if (!self.button) { self.button = [CALayer layer]; made = YES; }
            button = self.button;
        }
    }
    if (moved) {
        [CATransaction begin]; [CATransaction setAnimationDuration:time];
        if (was != NSNotFound) self.texts[was].transform = CATransform3DIdentity;
        old.opacity = 0;
        old.transform = CATransform3DMakeScale(0.5, 0.5, 1);
        [CATransaction commit];
    }
    if (at != NSNotFound) {
        if (made) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            button.cornerCurve = kCACornerCurveContinuous;
            button.contentsScale = self.textScale;
            CALayer *symbol = [CALayer layer];
            symbol.contentsScale = self.textScale;
            [button addSublayer:symbol];
            button.opacity = 0;
            button.transform = CATransform3DMakeScale(0.5, 0.5, 1);
            [self.floor addSublayer:button];
            [self place:at];
            [self dress];
            [CATransaction commit];
            [CATransaction flush];
        }
        [CATransaction begin]; [CATransaction setAnimationDuration:time];
        text.transform = CATransform3DMakeTranslation(0, round([self risenCentre:text tile:tile] - text.position.y), 0);
        button.opacity = pressed ? 0.6 : 1;
        button.transform = pressed ? CATransform3DMakeScale(0.88, 0.88, 1) : CATransform3DIdentity;
        [CATransaction commit];
    }
    if (old) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [old removeFromSuperlayer]; });
}
/// The Dock's own call, with the Dock's own words for the look.
- (void)dress {
    NSArray<CATextLayer *> *texts;
    NSArray<CALayer *> *lines;
    CALayer *button = nil;
    NSInteger zone = 0;
    @synchronized (self) {
        texts = [self.texts copy];
        lines = [self.lines copy];
        NSUInteger at = self.button ? [self.tileLayers indexOfObjectIdenticalTo:self.hovered] : NSNotFound;
        if (at != NSNotFound) { button = self.button; zone = self.zones[at].integerValue; }
    }
    BOOL dark = ((BOOL (*)(id, SEL))objc_msgSend)(dockGlobals, sel_registerName("darkDock"));
    self.dark = dark;
    for (CATextLayer *text in texts) {
        CGColorRef color = CGColorCreateGenericGray(dark ? 1 : 0, 0.55);
        text.foregroundColor = color;
        CGColorRelease(color);
    }
    if (button) {
        CGColorRef fill = CGColorCreateGenericGray(dark ? 1 : 0, 0.16);
        button.backgroundColor = fill;
        CGColorRelease(fill);
        dressSymbol(button, zone ? @"macwindow.on.rectangle" : @"square.grid.3x3.fill", 0, self.textScale, dark);
    }
    for (CALayer *line in lines) ((void (*)(id, SEL, unsigned long, unsigned long))objc_msgSend)(line, sel_registerName("setMaterialControl:appearance:"), 2, dark ? 0 : 1);
    for (NSUInteger i = 0; i < self.runBands.count; i++) [self applyRun:i];
    [self placeFocusAnimated:NO];
}

/// The app's lights changed: re-dress the bands and fade them in or out, the tiles standing where they are.
- (void)lightsChanged {
    [self mergeRuns];
    // The bands are made again only when there are more runs than bands (this runs for every step of a scroll).
    if (self.runBands.count < self.runStarts.count || !self.focusBand) [self arrangeRunBands];
    [self placeRunsAnimated:YES];
    [self placeFocusAnimated:YES];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    // The Dock's animation thread calls this, the main thread changes the lists.
    @synchronized (self) {
        for (NSUInteger i = 0; i < self.lines.count; i++) [self place:i];
        [self fitContainer];
        [self placeRunsAnimated:NO];
        [self placeFocusAnimated:NO];
        [self placeHole];
    }
}
/// One line and number for each of these tiles. A tile keeps the ones it has; a change of what is in sight is a fade.
- (void)follow:(NSArray<CALayer *> *)tiles numbers:(NSArray<NSString *> *)numbers veils:(NSArray<NSNumber *> *)veils {
    NSArray<CALayer *> *oldTiles, *oldLines, *oldTexts;
    // Under the lock only the lists are read and changed. The layers are made and touched outside it: the animation thread takes this lock while the Dock holds a layer's lock (a tile's position changes there), so no thread may want a layer's lock while holding this one.
    @synchronized (self) {
        oldTiles = [self.tileLayers copy];
        oldLines = [self.lines copy];
        oldTexts = [self.texts copy];
    }
    NSMutableArray<CALayer *> *lines = [NSMutableArray array];
    NSMutableArray<CATextLayer *> *texts = [NSMutableArray array];
    BOOL added = NO;
    for (CALayer *tile in tiles) {
        NSUInteger had = [oldTiles indexOfObjectIdenticalTo:tile];
        if (had != NSNotFound) { [lines addObject:oldLines[had]]; [texts addObject:(CATextLayer *)oldTexts[had]]; continue; }
        CALayer *line = [CALayer layer];
        line.contentsScale = self.textScale;
        line.opacity = 0;
        [lines addObject:line];
        CATextLayer *text = [CATextLayer layer];
        text.opacity = 0;
        text.font = (__bridge CFTypeRef)[NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
        text.alignmentMode = kCAAlignmentCenter;
        text.contentsScale = self.textScale;
        [texts addObject:text];
        added = YES;
    }
    @synchronized (self) {
        [self.tileLayers setArray:tiles];
        [self.lines setArray:lines];
        [self.texts setArray:texts];
        self.numbers = numbers;
        self.veils = veils;
    }
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < texts.count; i++) {
        if (lines[i].superlayer != self.floor) [self.floor addSublayer:lines[i]];
        if (texts[i].superlayer != self.floor) [self.floor addSublayer:texts[i]];
    }
    for (CALayer *line in oldLines) if ([lines indexOfObjectIdenticalTo:line] == NSNotFound) [line removeFromSuperlayer];
    for (CATextLayer *text in oldTexts) if ([texts indexOfObjectIdenticalTo:text] == NSNotFound) [text removeFromSuperlayer];
    [self mergeRuns];
    [self arrangeRunBands];
    [self placeRunsAnimated:NO];
    for (NSUInteger i = 0; i < texts.count; i++) {
        if (![texts[i].string isEqual:numbers[i]]) texts[i].string = numbers[i];
        [self place:i];
    }
    [self placeFocusAnimated:NO];
    if (added) [self dress];
    [CATransaction commit];
    [CATransaction begin]; [CATransaction setAnimationDuration:0.18];
    BOOL groupBefore = NO;
    for (NSUInteger i = 0; i < tiles.count; i++) {
        BOOL veiled = veils[i].boolValue;
        // A line stands before a head that has a shown group before it: the first head's line is not drawn, and it comes and goes with the veiled heads put before it while an icon is dragged.
        float line = veiled || !groupBefore ? 0 : 1, text = veiled ? 0 : 1;
        if (!veiled) groupBefore = YES;
        if (lines[i].opacity != line) lines[i].opacity = line;
        if (texts[i].opacity != text) texts[i].opacity = text;
    }
    [CATransaction commit];
    // A layer is watched once, and only for as long as it stands: watching every layer anew on each call was a remove for every tile at every drag frame, on the very objects the animation thread was telling.
    if (!self.observed) self.observed = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (CALayer *tile in [self.observed.allObjects copy])
        if ([tiles indexOfObjectIdenticalTo:tile] == NSNotFound) {
            [tile removeObserver:self forKeyPath:@"position"];
            [tile removeObserver:self forKeyPath:@"bounds"];
            [self.observed removeObject:tile];
        }
    for (CALayer *tile in tiles)
        if (![self.observed containsObject:tile]) {
            [tile addObserver:self forKeyPath:@"position" options:0 context:NULL];
            [tile addObserver:self forKeyPath:@"bounds" options:0 context:NULL];
            [self.observed addObject:tile];
        }
}
- (void)stop {
    CALayer *button;
    @synchronized (self) { button = self.button; self.button = nil; self.hovered = nil; }
    [button removeFromSuperlayer];
    self.holeTile = nil;
    self.endTile = nil;
    for (CALayer *layer in @[self.floor, self.template]) { [layer removeObserver:self forKeyPath:@"position"]; [layer removeObserver:self forKeyPath:@"bounds"]; }
    [self follow:@[] numbers:@[] veils:@[]];
}
@end
static char editorSymbolKey;
/// How much is seen of an editor button that can do nothing now.
static const float dimmed = 0.45;
/// Makes an editor button look like an app's icon without a colour: near white with a dark symbol in a light Dock, near black with a white one in a dark Dock. Drawn once at twice the pixels it has at rest (`rest`, an icon's size in pixels), and shown at the size its tile (`unit` points) has now.
static void dressEditor(CALayer *button, NSString *name, BOOL dark, CGFloat rest, CGFloat unit) {
    CALayer *symbol = button.sublayers.firstObject;
    NSString *key = [NSString stringWithFormat:@"%@ %d %.0f", name, dark, rest];
    if (![objc_getAssociatedObject(symbol, &editorSymbolKey) isEqual:key]) {
        NSImageSymbolConfiguration *look = [[NSImageSymbolConfiguration configurationWithPointSize:rest * 0.72 weight:NSFontWeightSemibold]
            configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[[NSColor colorWithWhite:dark ? 0.96 : 0.2 alpha:1]]]];
        NSImage *image = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:look];
        NSRect rect = NSMakeRect(0, 0, image.size.width, image.size.height);
        CGImageRef glyph = image ? [image CGImageForProposedRect:&rect context:nil hints:nil] : NULL;
        if (!glyph) return;
        NSGradient *light = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:dark ? 0.12 : 0.88 alpha:1] endingColor:[NSColor colorWithWhite:dark ? 0.26 : 1 alpha:1]];
        NSImage *plate = [NSImage imageWithSize:NSMakeSize(8, 256) flipped:NO drawingHandler:^BOOL(NSRect area) { [light drawInRect:area angle:90]; return YES; }];
        NSRect whole = NSMakeRect(0, 0, 8, 256);
        button.contents = (__bridge id)[plate CGImageForProposedRect:&whole context:nil hints:nil];
        button.masksToBounds = YES;
        button.borderColor = [NSColor colorWithWhite:dark ? 1 : 0 alpha:dark ? 0.2 : 0.12].CGColor;
        symbol.contentsGravity = kCAGravityResizeAspect;
        symbol.minificationFilter = kCAFilterTrilinear;
        symbol.contents = (__bridge id)glyph;
        symbol.contentsScale = CGImageGetWidth(glyph) / image.size.width;   // 2 when any Retina display is connected, whichever this bar is on
        objc_setAssociatedObject(symbol, &editorSymbolKey, key, OBJC_ASSOCIATION_RETAIN);
    }
    CGImageRef glyph = (__bridge CGImageRef)symbol.contents;
    CGFloat each = unit / (2 * rest) / symbol.contentsScale;
    symbol.bounds = CGRectMake(0, 0, CGImageGetWidth(glyph) * each, CGImageGetHeight(glyph) * each);
    symbol.position = CGPointMake(button.bounds.size.width / 2, button.bounds.size.height / 2);
}
/// The PaneFlip button at the left end of every bar, stood in the floor over the first tile, the spacer `toolOf` made for it, with a line right of it like the one before a zone's number.
/// It is a layer like the heads' buttons and follows the tile whenever the Dock moves it. It is as high and as round as a zone's button, as wide as its icon needs, and centred on the icons; it has a background only while the pointer is on it.
/// A click on it is told to the app through `pointerAt`.
@interface PaneFlipToolbar : NSObject
@property(nonatomic, strong) CALayer *floor;
/// The tile of the button's room. It carries the button's name.
@property(nonatomic, strong) CALayer *tile;
/// The start button's tile: the Dock rounds a tile's width, and measured by their own the two buttons would come out a step apart.
@property(nonatomic, strong) CALayer *startTile;
/// The Dock's own separator line of the floor (its height and place are the icons'); nil when the floor has none.
@property(nonatomic, strong) CALayer *template;
@property(nonatomic, strong) CALayer *button;
@property(nonatomic, strong) CALayer *line;
@property(nonatomic) CGFloat scale;
/// The code `buttonAt:` returns for the button (a zone's place, or the app's codes).
@property(nonatomic) NSInteger code;
/// The width of the button's tile, in tiles.
@property(nonatomic) CGFloat units;
/// The other layers `place` measures by (the glass, the Dock's line, those of `trashSide`), which move in their own time.
@property(nonatomic, copy) NSArray<CALayer *> *measured;
/// The end button on the bar with the Trash: the Dock's separator tile, the Trash's and the separator's line.
@property(nonatomic, copy) NSArray<CALayer *> *trashSide;
/// At the bar's right end: its line stands left of it and it shows a symbol, not the app's icon.
@property(nonatomic) BOOL atEnd;
/// The button of a zone's apps that are not running: it stands in the middle of its tile, with no line.
@property(nonatomic) BOOL closedApps;
/// Those apps are hidden.
@property(nonatomic) BOOL hides;
/// A button of the layout editor (as in `editorButtons`): it stands in the middle of its tile, as large as an icon's picture; a separator is the line alone.
/// Atomic: the Dock's animation thread reads it as it places the button.
@property(copy) NSArray *editor;
/// The size of an icon at rest, in points: the symbol is drawn for it once, and scaled with the tile while that grows.
@property(nonatomic) CGFloat rest;
@property(nonatomic) BOOL hovered;
@property(nonatomic) BOOL pressed;
@property(nonatomic) int dressedLook; // 0: not dressed yet, 1: light Dock, 2: dark Dock
- (void)place;
- (void)dress;
- (void)hover:(BOOL)hovered;
- (NSInteger)buttonAt:(CGPoint)point;
- (void)press:(BOOL)pressed;
- (void)stop;
@end
@implementation PaneFlipToolbar
- (void)place {
    CALayer *tile = self.tile, *ground = self.floor, *root = rootOf(ground);
    if (!tile.superlayer || !root) return;
    CGRect frame = [tile.superlayer convertRect:tile.frame toLayer:ground];
    if (self.editor) return [self placeEditor:frame];
    if (frame.size.width < 1 || !self.startTile.superlayer) return;
    CGFloat unit = frame.size.width / self.units, start = [self.startTile.superlayer convertRect:self.startTile.frame toLayer:ground].size.width / toolUnits;
    // More than the rounding apart, one of the two is magnified: each grows with its own tile.
    if (fabs(unit - start) < 2) unit = start;
    CGFloat scale = self.scale, middle = self.template ? CGRectGetMidY(self.template.frame) : CGRectGetMidY(frame), bottom = 0;
    // The size of a zone's button; without the Dock's line, a square.
    CGSize size = self.template ? zoneButtonSize(self.template, unit, &bottom) : CGSizeMake(evenPoints(unit * (headUnits - 0.38)), evenPoints(unit * (headUnits - 0.38)));
    // The hover frame: the zone button's height, wide enough for the icon with the same padding around it (the icon is half again as wide as a symbol).
    // Both buttons take the app icon's proportions, so their frames are the same.
    CGSize icon = toolIconPixels(size, scale, NO);
    CGFloat wide = evenPoints(MAX(size.width, size.width + (icon.width - icon.height) / scale));
    // The size of a zone's button for its open windows.
    if (self.closedApps) { wide = size.width; if (self.template) size.height = zoneButtonHeight(self.template, unit, size, bottom); }
    CGFloat side = MIN(wide, size.height);
    CGFloat lineX = buttonLineX(frame, unit, self.atEnd);
    if (self.trashSide) {
        // The Trash stands midway between the Dock's separator and this line; with a minimized window or a folder before it, as far from this line as the separator is from its neighbour.
        CALayer *separator = self.trashSide[0], *trash = self.trashSide[1];
        CGRect before = [separator.superlayer convertRect:separator.frame toLayer:root], its = [trash.superlayer convertRect:trash.frame toLayer:root];
        CGFloat other = CGRectGetMidX([ground convertRect:self.trashSide[2].frame toLayer:root]);
        CGFloat x = CGRectGetMinX(its) - CGRectGetMaxX(before) < 2 ? 2 * CGRectGetMidX(its) - other : CGRectGetMaxX(its) + CGRectGetMaxX(before) - other;
        if (separator.superlayer && trash.superlayer && other > CGRectGetMinX(before) && other < CGRectGetMaxX(before)) lineX = [root convertPoint:CGPointMake(x, 0) toLayer:ground].x;
    }
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.button.bounds = CGRectMake(0, 0, wide, size.height);
    self.button.cornerRadius = side * 0.32;
    if (self.closedApps) {
        self.button.position = snapped(ground, CGPointMake(CGRectGetMidX(frame), middle), scale);
        [CATransaction commit];
        // Hidden, the icons come out as it moves left; shown, they stand right of it and go in there.
        // As high as the digits of the zones' numbers.
        CGFloat digits = [NSFont systemFontOfSize:round(self.template.bounds.size.height * 0.3) weight:NSFontWeightSemibold].capHeight;
        if (self.dressedLook) dressSymbol(self.button, self.hides ? @"chevron.left" : @"chevron.right", self.template ? digits : 0, scale, self.dressedLook == 2);
        return;
    }
    // On a whole pixel of the screen, as a zone's line is.
    CGPoint onRoot = [ground convertPoint:CGPointMake(lineX - 0.5, 0) toLayer:ground.superlayer];
    onRoot.x = round(onRoot.x * scale) / scale;
    self.line.bounds = CGRectMake(0, 0, 1, self.template ? self.template.bounds.size.height : unit);
    lineX = [root convertPoint:onRoot toLayer:ground].x + 0.5;
    self.line.position = CGPointMake(lineX, middle);
    // Midway between the glass's edge and the near side of the line. The tile says neither: the glass goes on past it, by the same room when it is magnified.
    CALayer *glass = glassOf(ground);
    CGFloat edge = self.atEnd ? CGRectGetMaxX(glass ? glass.frame : frame) : CGRectGetMinX(glass ? glass.frame : frame);
    self.button.position = snapped(ground, CGPointMake((edge + lineX + (self.atEnd ? 0.5 : -0.5)) / 2, middle), scale);
    [CATransaction commit];
    if (self.dressedLook) dressIcon(self.button, scale, self.dressedLook == 2, self.atEnd);
}
/// `frame`: the tile's, in the floor's coordinates.
- (void)placeEditor:(CGRect)frame {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    CGFloat unit = MIN(frame.size.width, frame.size.height);
    // The icons' middle is the Dock's line's, not the tile's; a magnified one grows upwards.
    CGFloat y = self.template ? CGRectGetMidY(self.template.frame) + (self.line ? 0 : MAX(unit - self.rest, 0) / 2) : CGRectGetMidY(frame);
    CGPoint middle = snapped(self.floor, CGPointMake(CGRectGetMidX(frame), y), self.scale);
    if (self.line) {
        // It grows with its tile.
        self.line.bounds = CGRectMake(0, 0, 1, (self.template ? self.template.bounds.size.height : self.rest) * MIN(frame.size.width / (self.rest * separatorUnits), 1));
        self.line.position = CGPointMake(middle.x + 0.5, middle.y);
    } else {
        // An icon's picture starts 0.11 past its tile's edge.
        CGFloat side = evenPoints(unit * 0.78);
        self.button.bounds = CGRectMake(0, 0, side, side);
        self.button.cornerRadius = side * 0.26;
        self.button.borderWidth = 1 / self.scale;
        self.button.position = middle;
        if (self.dressedLook) dressEditor(self.button, self.editor[2], self.dressedLook == 2, self.rest * self.scale, unit);
    }
    [CATransaction commit];
}
- (void)setMeasured:(NSArray<CALayer *> *)layers {
    if (_measured == layers || [_measured isEqualToArray:layers]) return;
    for (NSString *key in @[@"position", @"bounds"]) {
        for (CALayer *layer in _measured) [layer removeObserver:self forKeyPath:key];
        for (CALayer *layer in layers) [layer addObserver:self forKeyPath:key options:0 context:NULL];
    }
    _measured = [layers copy];
}
/// The button's background shows while the pointer is on it, fading in and out as the zone buttons do.
- (void)paint:(BOOL)animated {
    BOOL dark = self.dressedLook == 2;
    NSTimeInterval time = animated && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? 0.22 : 0;
    [CATransaction begin];
    if (time) [CATransaction setAnimationDuration:time]; else [CATransaction setDisableActions:YES];
    CGColorRef fill = CGColorCreateGenericGray(dark ? 1 : 0, self.hovered && !self.editor ? 0.16 : 0);   // an icon has no hover
    self.button.backgroundColor = fill;
    CGColorRelease(fill);
    [CATransaction commit];
}
- (void)hover:(BOOL)hovered {
    if (hovered == self.hovered) return;
    self.hovered = hovered;
    if (self.dressedLook) [self paint:YES];
}
- (void)dress {
    BOOL dark = dockGlobals && ((BOOL (*)(id, SEL))objc_msgSend)(dockGlobals, sel_registerName("darkDock"));
    if (self.dressedLook == (dark ? 2 : 1)) return;
    self.dressedLook = dark ? 2 : 1;
    [self paint:NO];
    [self place];
    SEL material = sel_registerName("setMaterialControl:appearance:");
    if ([self.line respondsToSelector:material]) ((void (*)(id, SEL, unsigned long, unsigned long))objc_msgSend)(self.line, material, 2, dark ? 0 : 1);
}
/// The button under a point of the bar's display (x from its left edge, y up from its bottom edge, as `zoneAt:tile:`): its code, or 0.
- (NSInteger)buttonAt:(CGPoint)point {
    if (self.editor && (![self.editor[1] boolValue] || [self.button animationForKey:holdKey])) return 0;   // also none that is out of sight
    CALayer *root = rootOf(self.floor);
    CGRect frame = CGRectInset([self.floor convertRect:self.button.frame toLayer:root], -1, -3);
    return CGRectContainsPoint(frame, point) ? self.code : 0;
}
- (void)press:(BOOL)pressed {
    if (pressed == self.pressed) return;
    self.pressed = pressed;
    [CATransaction begin]; [CATransaction setAnimationDuration:0.1];
    self.button.opacity = pressed ? 0.6 : self.editor && ![self.editor[1] boolValue] ? dimmed : 1;
    self.button.transform = pressed ? CATransform3DMakeScale(0.88, 0.88, 1) : CATransform3DIdentity;
    [CATransaction commit];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    // The Dock's animation thread calls this.
    [self place];
}
- (void)stop {
    self.measured = nil;
    for (CALayer *layer in @[self.floor, self.tile]) { [layer removeObserver:self forKeyPath:@"position"]; [layer removeObserver:self forKeyPath:@"bounds"]; }
    [self.button removeFromSuperlayer];
    [self.line removeFromSuperlayer];
}
@end
/// The PaneFlip button follows the pointer, and stays hovered while the Settings window is open (the pointer on or off it): one look at the pointer as a move would give.
static void syncToolbarHover(void) {
    CGEventRef pointer = CGEventCreate(NULL);
    if (!pointer) return;
    pointerAt(kCGEventMouseMoved, pointer);
    CFRelease(pointer);
}
static void unhoverClosed(PaneFlipBarGroups *state) { for (PaneFlipToolbar *button in state->closedButtons.allValues) [button hover:NO]; }
static void removeEditorToolbars(PaneFlipBarGroups *state) {
    for (PaneFlipToolbar *button in state->editorToolbars.allValues) [button stop];
    [state->editorToolbars removeAllObjects];
}
static void removeOneToolbar(PaneFlipToolbar *__strong *slot) {
    [*slot stop];
    *slot = nil;
}
static void removeToolbar(PaneFlipBarGroups *state) {
    removeOneToolbar(&state->toolbar);
    removeOneToolbar(&state->endbar);
    for (PaneFlipToolbar *button in state->closedButtons.allValues) [button stop];
    [state->closedButtons removeAllObjects];
}
/// Every button of a bar but the zones' own.
static NSArray<PaneFlipToolbar *> *buttonsOf(PaneFlipBarGroups *state) {
    NSMutableArray *all = [state->closedButtons.allValues mutableCopy] ?: [NSMutableArray array];
    [all addObjectsFromArray:state->editorToolbars.allValues];
    if (state->toolbar) [all addObject:state->toolbar];
    if (state->endbar) [all addObject:state->endbar];
    return all;
}
/// Whether what a button opens is open: PaneFlip's Settings or System Settings.
static BOOL toolbarLit(PaneFlipToolbar *toolbar) {
    return toolbar.closedApps || toolbar.editor ? NO : toolbar.atEnd ? systemSettingsOpen : settingsOpen;
}
/// A button over a tile, which it follows.
static PaneFlipToolbar *makeToolbar(id bar, CALayer *floor, CALayer *tile) {
    PaneFlipToolbar *toolbar = [PaneFlipToolbar new];
    toolbar.floor = floor;
    toolbar.tile = tile;
    toolbar.scale = scaleOfBar(bar);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    CALayer *button = [CALayer layer], *symbol = [CALayer layer];
    button.cornerCurve = kCACornerCurveContinuous;
    button.contentsScale = symbol.contentsScale = toolbar.scale;
    [button addSublayer:symbol];
    [floor addSublayer:button];
    toolbar.button = button;
    [CATransaction commit];
    for (CALayer *layer in @[floor, tile]) {
        [layer addObserver:toolbar forKeyPath:@"position" options:0 context:NULL];
        [layer addObserver:toolbar forKeyPath:@"bounds" options:0 context:NULL];
    }
    return toolbar;
}
/// Puts one button and its line over a tile (made again when the Dock has given the bar another floor or tile layer), whatever the zones are.
static void drawOneToolbar(PaneFlipBarGroups *state, PaneFlipToolbar *__strong *slot, id tileID, BOOL atEnd, NSInteger code, CALayer *floor, CALayer *otherLine) {
    id bar = state->bar;
    CALayer *tile = tileID ? layerOfTile(tileID) : nil;
    if (!floor || !tile || !tile.superlayer) { removeOneToolbar(slot); return; }
    PaneFlipToolbar *toolbar = *slot;
    if (!toolbar || toolbar.floor != floor || toolbar.tile != tile) {
        removeOneToolbar(slot);
        toolbar = *slot = makeToolbar(bar, floor, tile);
        toolbar.atEnd = atEnd;
        toolbar.closedApps = code > closedAppsButton;
        toolbar.units = toolbar.closedApps ? closedUnits : atEnd ? tailUnitsOf(bar) : toolUnits;
        toolbar.code = code;
        if (!toolbar.closedApps) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            toolbar.line = [CALayer layer];
            toolbar.line.contentsScale = toolbar.scale;
            [floor addSublayer:toolbar.line];
            [CATransaction commit];
        }
    }
    toolbar.startTile = layerOfTile(toolOf(state));
    toolbar.template = nil;
    for (CALayer *line in [floor.sublayers copy])
        if (isLine(line) && line != state->toolbar.line && line != otherLine && line != state->endbar.line && (!state->follower || [state->follower.lines indexOfObjectIdenticalTo:line] == NSNotFound)) toolbar.template = line;
    if (atEnd && bar == dockBar) {
        CALayer *separator = nil, *trash = nil;
        for (id each in [tilesOf(bar) copy])
            if (isKind(each, @"DOCKSeparatorTile")) separator = layerOfTile(each);
            else if (isKind(each, @"DOCKTrashTile")) trash = layerOfTile(each);
        toolbar.trashSide = separator && trash && toolbar.template ? @[separator, trash, toolbar.template] : nil;
    }
    NSMutableArray *measured = [NSMutableArray arrayWithArray:toolbar.trashSide ?: @[]];
    CALayer *glass = glassOf(floor);
    if (glass) [measured addObject:glass];
    if (toolbar.template && !toolbar.trashSide) [measured addObject:toolbar.template];   // else it is there already
    toolbar.measured = measured;
    [toolbar place];
    [toolbar dress];
    // A button whose window is open stays hovered: PaneFlip's Settings for the first, System Settings for the end one.
    if (toolbarLit(toolbar)) [toolbar hover:YES];
}
/// The layer of the bar's window that the lines and buttons stand in.
static CALayer *floorOf(id bar) {
    id window = send0(bar, "dockWindow");
    CALayer *root = [window respondsToSelector:sel_registerName("layer")] ? send0(window, "layer") : nil, *floor = nil;
    for (CALayer *candidate in [root.sublayers copy]) if ([NSStringFromClass([candidate class]) containsString:@"Floor"]) floor = candidate;
    return floor;
}
/// The layers of all that stands in the bar: tiles, dots, lines, numbers, bands and buttons, without the glass and what lies under it.
static NSArray<CALayer *> *itemLayers(PaneFlipBarGroups *state) {
    CALayer *floor = floorOf(state->bar), *glass = glassOf(floor);
    NSArray<CALayer *> *all = [floor.sublayers copy];
    NSUInteger at = glass ? [all indexOfObjectIdenticalTo:glass] : NSNotFound;
    NSMutableArray *items = [NSMutableArray array];
    if (at != NSNotFound) [items addObjectsFromArray:[all subarrayWithRange:NSMakeRange(at + 1, all.count - at - 1)]];
    if (state->follower.bandContainer) [items addObject:state->follower.bandContainer];
    // The tiles and their dots stand beside the floor.
    for (CALayer *layer in [rootOf(floor).sublayers copy]) if ([NSStringFromClass(layer.class) hasPrefix:@"DOCK"]) [items addObject:layer];
    return items;
}
/// Puts the Dock's own lines back in sight (`drawEditor` hides them), with none of ours in the bar.
static void showFloorLines(PaneFlipBarGroups *state) {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (CALayer *line in [floorOf(state->bar).sublayers copy]) if (isLine(line)) line.hidden = NO;
    [CATransaction commit];
}
/// The bar while the layout editor is open: its buttons, and no line, number or button of ours or the Dock's beside them.
static void drawEditor(PaneFlipBarGroups *state) {
    removeLines(state);
    removeToolbar(state);
    CALayer *floor = floorOf(state->bar), *template = nil;
    NSArray *ours = [state->editorToolbars.allValues valueForKey:@"line"];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (CALayer *line in [floor.sublayers copy]) if (isLine(line) && [ours indexOfObjectIdenticalTo:line] == NSNotFound) { line.hidden = YES; template = line; }
    [CATransaction commit];
    for (NSNumber *code in state->editorToolbars.allKeys) if (!state->editorTiles[code]) { [state->editorToolbars[code] stop]; [state->editorToolbars removeObjectForKey:code]; }
    for (NSArray *button in editorButtons) {
        CALayer *tile = layerOfTile(state->editorTiles[button[0]]);
        PaneFlipToolbar *toolbar = state->editorToolbars[button[0]];
        if (toolbar && (toolbar.floor != floor || toolbar.tile != tile)) { [toolbar stop]; [state->editorToolbars removeObjectForKey:button[0]]; toolbar = nil; }
        if (!floor || !tile.superlayer) continue;
        if (!toolbar) {
            [CATransaction begin];   // held in the same frame as it comes
            toolbar = state->editorToolbars[button[0]] = makeToolbar(state->bar, floor, tile);
            toolbar.code = [button[0] integerValue];
            if (isSeparator(button)) {
                [CATransaction begin]; [CATransaction setDisableActions:YES];
                toolbar.line = [CALayer layer];
                toolbar.line.contentsScale = toolbar.scale;
                [floor addSublayer:toolbar.line];
                [CATransaction commit];
            }
            if (state->turn == turnSizing) { hold(toolbar.button); if (toolbar.line) hold(toolbar.line); }
            [CATransaction commit];
        }
        BOOL enabled = [button[1] boolValue];
        toolbar.editor = button;
        toolbar.template = template;
        toolbar.rest = [[state->bar valueForKey:@"desiredTileSize"] floatValue];
        [toolbar place];
        [toolbar dress];
        if (!enabled) [toolbar hover:NO];
        if (!toolbar.pressed) toolbar.button.opacity = enabled ? 1 : dimmed;
    }
    watchPointer();
}
/// The buttons of a bar: PaneFlip's at its start, System Settings' at its end and one for each zone with apps that are not running.
static void drawToolbar(PaneFlipBarGroups *state) {
    id bar = state->bar;
    CALayer *floor = floorOf(bar);
    if (!floor) { removeToolbar(state); return; }
    drawOneToolbar(state, &state->toolbar, toolOf(state), NO, openSettingsButton, floor, state->endbar.line);
    drawOneToolbar(state, &state->endbar, tailOf(state), YES, systemSettingsButton, floor, state->toolbar.line);
    NSArray *standing = tilesOf(bar);
    for (NSNumber *zone in state->closed) {
        id tile = [standing indexOfObjectIdenticalTo:state->closed[zone]] == NSNotFound ? nil : state->closed[zone];
        PaneFlipToolbar *button = state->closedButtons[zone];
        drawOneToolbar(state, &button, tile, NO, closedAppsButton + zone.integerValue, floor, nil);
        state->closedButtons[zone] = button;
    }
    for (NSArray *entry in state->shown) {
        PaneFlipToolbar *button = entry.count > 6 ? state->closedButtons[entry[0]] : nil;
        button.hides = [entry[5] boolValue];
        [button place];
    }
    // Before the pointer comes: the Dock takes the name as the pointer enters the tile, and the panes in System Settings' menu come from a plug-in that a new tile loads in its own time.
    nameToolbar(state);
    settingsAppTile(state);
    watchPointer();
}
static void nameTile(id tile, NSString *name) {
    SEL set = sel_registerName("setLabel:stripAppSuffix:");
    if (name.length && [tile respondsToSelector:set] && ![send0(tile, "label") isEqual:name]) ((void (*)(id, SEL, id, BOOL))objc_msgSend)(tile, set, name, NO);
}
/// The Dock shows the name of the tile under the pointer, so the button's tile is named for it (the words are the app's, from a file like the heads'); so are the tiles under the zones' buttons of apps that are not running.
static void nameToolbar(PaneFlipBarGroups *state) {
    NSString *folder = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock"];
    nameTile(toolOf(state), [NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"label-paneflip"] encoding:NSUTF8StringEncoding error:nil]);
    for (NSArray *entry in state->shown)
        if (entry.count > 6) nameTile(state->closed[entry[0]], [NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:[entry[5] boolValue] ? @"label-closed-show" : @"label-closed-hide"] encoding:NSUTF8StringEncoding error:nil]);
    // The system's own name of System Settings, from its app.
    nameTile(tailOf(state), appNameAtURL([NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:systemSettingsBundle]));
}

/// Takes every line of ours in the bar away at once, with no fade.
static void removeLines(PaneFlipBarGroups *state) {
    [state->follower stop];
    state->follower = nil;
}

/// The Dock centres a tile's name over the tile; a head's number and button stand right of that, so its name is put over them, from where they are and not from the tile: the same pixel.
static void (*oldLabelUpdate)(id, SEL);
static void labelUpdate(id self, SEL _cmd) {
    // Before the Dock's update, which lets go of the tile once the name has faded out.
    id tile = [self respondsToSelector:sel_registerName("source")] ? send0(self, "source") : nil;
    if (tile) {
        if (!nameLabels) nameLabels = [NSHashTable weakObjectsHashTable];
        [nameLabels addObject:self];
    }
    oldLabelUpdate(self, _cmd);
    // The Dock's update shows it again every time.
    if (tile && quiet) ((CALayer *)self).hidden = YES;
    if (!tile || !objc_getAssociatedObject(tile, &headKey)) return;
    CALayer *label = self, *layer = layerOfTile(tile);
    for (PaneFlipBarGroups *state in states) {
        PaneFlipToolbar *toolbars[2] = {state->toolbar, state->endbar};
        for (int i = 0; i < 2; i++) {
            PaneFlipToolbar *toolbar = toolbars[i];
            if (!toolbar || layer != toolbar.tile) continue;
            // The name of the tile is put over its button, not over the tile's middle (also while it fades out after the pointer has left).
            CGFloat middle = [toolbar.floor convertPoint:toolbar.button.position toLayer:label.superlayer].x;
            CGRect frame = label.frame;
            frame.origin.x = floor(middle - frame.size.width / 2) - !((long)frame.size.width & 1);
            label.frame = frame;
            return;
        }
        PaneFlipLineFollower *follower = state->follower;
        CATextLayer *text = nil;
        @synchronized (follower) {
            NSUInteger at = follower ? [follower.tileLayers indexOfObjectIdenticalTo:layer] : NSNotFound;
            if (at != NSNotFound) text = follower.texts[at];
        }
        if (!text) continue;
        // Outside the follower's lock: the animation thread takes it while the Dock holds a layer's lock (see follow:).
        CGFloat middle = [follower.floor convertPoint:text.position toLayer:label.superlayer].x;
        CGRect frame = label.frame;
        // The Dock draws a name's arrow a point right of the middle of an even width, half a point of an odd one.
        frame.origin.x = floor(middle - frame.size.width / 2) - !((long)frame.size.width & 1);
        label.frame = frame;
        return;
    }
}
/// A zone's head, and the one before the tiles without a zone, have no menu (a press would offer to take them out of the Dock) and have a name, which the Dock shows over it as it shows an app's.
/// The PaneFlip button keeps the Dock's own menu, filled with the app's items (DockMenu.swift), so the Dock draws, runs and hides the label for it as for any tile.
extern void *PaneFlipFillDockMenu(void *group, void *template);
static id (*oldSpacerMenu)(id, SEL, NSUInteger);
static id (*oldFileTileMenu)(id, SEL, unsigned long);
static void filterItems(id group);
static id spacerMenu(id self, SEL _cmd, NSUInteger options) {
    for (PaneFlipBarGroups *state in states) {
        if (isToolTile(state, self)) {
            id group = oldSpacerMenu(self, _cmd, options);
            // The app tile's menu is the source of an item without a mark, and of the Dock's own separator item.
            id template = nil;
            if (oldFileTileMenu) {
                id tile = madeTile(state, @"com.apple.finder");
                if (tile) template = oldFileTileMenu(tile, sel_registerName("createMenu:"), options);
            }
            if (!group) group = template;
            if (!group) return nil;
            @try {
                id filled = (__bridge id)PaneFlipFillDockMenu((__bridge void *)group, (__bridge void *)(template ?: group));
                return filled;
            }
            @catch (id exception) { os_log_error(groupsLog(), "groups: the button's menu threw %{public}@", exception); }
            return nil;
        }
        // The System Settings button has the system's own menu of its tile, less Keep in Dock and Remove from Dock. Never the spacer's menu, which offers to remove it.
        if (isTailTile(state, self)) {
            id tile = settingsAppTile(state);
            if (!tile || !oldFileTileMenu) return nil;
            @try {
                NSRunningApplication *settings = [NSRunningApplication runningApplicationsWithBundleIdentifier:systemSettingsBundle].firstObject;
                // Always stop first: opened again after a quit, the tile still acts with the old serial number.
                tellActing(tile, NO, 0);
                if (settings) tellActing(tile, YES, settings.processIdentifier);
                id menu = oldFileTileMenu(tile, sel_registerName("createMenu:"), options);
                if (!menu) return nil;
                filterItems(menu);
                return menu;
            }
            @catch (id exception) { os_log_error(groupsLog(), "groups: the end button's menu threw %{public}@", exception); }
            return nil;
        }
        if ([state->spacers indexOfObjectIdenticalTo:self] != NSNotFound || [state->closed.allValues indexOfObjectIdenticalTo:self] != NSNotFound || [state->editorTiles.allValues indexOfObjectIdenticalTo:self] != NSNotFound) return nil;
    }
    return oldSpacerMenu(self, _cmd, options);
}
static void dressHeads(PaneFlipBarGroups *state) {
    if (!oldSpacerMenu) {
        Method method = class_getInstanceMethod(objc_getClass("DOCKSpacerTile"), sel_registerName("createMenu:"));
        if (method && !strcmp(method_getTypeEncoding(method), "@24@0:8Q16")) oldSpacerMenu = (void *)method_setImplementation(method, (IMP)spacerMenu);
    }
    if (!oldLabelUpdate) {
        Method method = class_getInstanceMethod(objc_getClass("DOCKLabelLayer"), sel_registerName("update"));
        if (method && !strcmp(method_getTypeEncoding(method), "v16@0:8")) oldLabelUpdate = (void *)method_setImplementation(method, (IMP)labelUpdate);
    }
    NSString *folder = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock"];
    NSString *zoneLabel = [NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"label"] encoding:NSUTF8StringEncoding error:nil];
    NSString *allLabel = [NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"label-all"] encoding:NSUTF8StringEncoding error:nil];
    SEL set = sel_registerName("setLabel:stripAppSuffix:");
    for (NSUInteger i = 0; i < state->spacers.count && i < state->numbers.count; i++) {
        NSString *label = state->zones[i].integerValue ? zoneLabel : allLabel;
        id spacer = state->spacers[i];
        if (label.length && [spacer respondsToSelector:set] && ![send0(spacer, "label") isEqual:label])
            ((void (*)(id, SEL, id, BOOL))objc_msgSend)(spacer, set, label, NO);
    }
}

/// A tile's menu is a MenuGroup (a Swift object) of MenuItems, each with the command number of the DockMenus.plist template. A zoned app's Options submenu offers
/// "Keep in Dock" and "Remove from Dock" as if its tile were an ordinary Dock icon: the two are taken out of the group, so the submenu never shows them.
static const int keepInDock = 1002, removeFromDock = 1004, optionsCommand = 10000;
/// The items of a MenuGroup: at +16 a Swift array (count at +16 of its storage, elements from +32, one word each, the top bit set for a MenuGroup);
/// a MenuItem's command is the number at +44 and its submenu at +72. From this Dock build, as the rest of the file.
/// Every address is read through the kernel first: a pointer that is not a real object leaves the menu as it is, never a crash.
static BOOL readWord(uintptr_t address, uintptr_t *word) {
    vm_size_t size = 0;
    if (address < 0x1000) return NO;
    return vm_read_overwrite(mach_task_self(), (vm_address_t)address, sizeof *word, (vm_address_t)word, &size) == KERN_SUCCESS && size == sizeof *word;
}
static void filterItems(id group) {
    uintptr_t store = 0, count = 0;
    if (!readWord((uintptr_t)(__bridge void *)group + 16, &store) || !store) return;
    if (!readWord(store + 16, &count) || !count || count > 100) return;
    Class itemClass = objc_getClass("DockCore.MenuItem");
    uintptr_t kept = 0;
    uintptr_t options[16];
    NSUInteger optionCount = 0;
    for (uintptr_t i = 0; i < count; i++) {
        uintptr_t word = 0;
        if (!readWord(store + 32 + i * 8, &word)) continue;
        __unsafe_unretained id object = (__bridge id)(void *)(word & 0x7FFFFFFFFFFF);
        uintptr_t isa = 0;
        if (object && readWord((uintptr_t)(__bridge void *)object, &isa)) {
            if (object_getClass(object) == itemClass) {
                uintptr_t fields = 0;
                int command = readWord((uintptr_t)(__bridge void *)object + 40, &fields) ? (int)(fields >> 32) : 0;
                if (command == keepInDock || command == removeFromDock) continue;
                if (command == optionsCommand && optionCount < 16) options[optionCount++] = (uintptr_t)(__bridge void *)object;
            }
        }
        if (kept != i) *(uintptr_t *)(void *)(store + 32 + kept * 8) = word;
        kept++;
    }
    if (kept != count) {
        *(uintptr_t *)(void *)(store + 16) = kept;
        os_log_info(groupsLog(), "groups: %lu items of a zoned app's menu hidden", (unsigned long)(count - kept));
    }
    // The Options submenu is one level down; nothing deeper is followed, as only these two items are wanted.
    for (NSUInteger i = 0; i < optionCount; i++) {
        uintptr_t sub = 0, isa = 0;
        if (!readWord(options[i] + 72, &sub)) continue;
        sub &= 0x7FFFFFFFFFFF;
        if (sub && readWord(sub, &isa)) filterItems((__bridge id)(void *)sub);
    }
}
/// Whether a tile stands for an app of a zone. Finder is left out of the Options filtering (its Keep in Dock and Remove from Dock stay the system's);
/// it gets the zone items like any app.
static BOOL tileInAZone(id tile) {
    NSString *bundle = bundleOf(tile);
    if (!bundle || [bundle isEqualToString:@"com.apple.finder"]) return NO;
    for (NSArray *entry in groups) if ([entry[2] isEqualToString:bundle]) return YES;
    return NO;
}
static PaneFlipBarGroups *stateOfTile(id tile) {
    for (PaneFlipBarGroups *state in states)
        if ([tilesOf(state->bar) indexOfObjectIdenticalTo:tile] != NSNotFound) return state;
    return nil;
}
/// The place of the zone whose group the tile stands in (0: among the tiles without a zone).
static NSInteger zoneOfTile(id tile, PaneFlipBarGroups *state) {
    NSArray *tiles = [tilesOf(state->bar) copy];
    NSUInteger at = [tiles indexOfObjectIdenticalTo:tile];
    if (at == NSNotFound) return 0;
    NSString *after = nil;
    return zoneAt(state, tiles, at, &after);
}
/// The zones of a display as the menu lists them: "place<TAB>label" per zone, in the order they are numbered.
static NSString *zonesTextOf(NSString *display) {
    NSMutableString *text = [NSMutableString string];
    NSMutableSet<NSNumber *> *seen = [NSMutableSet set];
    for (NSArray *entry in groups) {
        if (![entry[3] isEqualToString:display] || [seen containsObject:entry[0]]) continue;
        [seen addObject:entry[0]];
        [text appendFormat:@"%@\t%@\n", entry[0], entry[4]];
    }
    return text;
}
extern unsigned int PaneFlipAddZoneMenuItems(void *group, const char *bundle, long zone, const char *zones);
/// The zone items of an app's own Dock menu (Add To Zone, or Remove From Zone and Send To Another Zone), in the Dock's wording.
static void addZoneItems(id menu, id tile) {
    if (!groups.count || !menu) return;
    NSString *bundle = bundleOf(tile);
    if (!bundle) return;
    PaneFlipBarGroups *state = stateOfTile(tile);
    NSString *display = state ? displayOf(state->bar) : nil;
    NSString *zones = display ? zonesTextOf(display) : nil;
    if (!zones.length) return;
    NSInteger zone = zoneOfTile(tile, state);
    // An app the groups say is in a zone whose group it is not in gets no Add To Zone.
    if (!zone && tileInAZone(tile)) return;
    if (PaneFlipAddZoneMenuItems((__bridge void *)menu, bundle.UTF8String, (long)zone, zones.UTF8String))
        os_log_info(groupsLog(), "groups: zone items in %{public}@'s menu (zone %ld)", bundle, (long)zone);
}
static id (*oldProcessTileMenu)(id, SEL, unsigned long);
static id fileTileMenu(id self, SEL _cmd, unsigned long options) {
    id menu = oldFileTileMenu(self, _cmd, options);
    if (groups.count && tileInAZone(self)) @try { filterItems(menu); } @catch (id exception) { os_log_error(groupsLog(), "groups: a zoned app's menu threw %{public}@", exception); }
    if (groups.count) @try { addZoneItems(menu, self); } @catch (id exception) { os_log_error(groupsLog(), "groups: an app's zone items threw %{public}@", exception); }
    return menu;
}
static id processTileMenu(id self, SEL _cmd, unsigned long options) {
    id menu = oldProcessTileMenu(self, _cmd, options);
    if (groups.count && tileInAZone(self)) @try { filterItems(menu); } @catch (id exception) { os_log_error(groupsLog(), "groups: a zoned app's menu threw %{public}@", exception); }
    if (groups.count) @try { addZoneItems(menu, self); } @catch (id exception) { os_log_error(groupsLog(), "groups: an app's zone items threw %{public}@", exception); }
    return menu;
}
/// Finder's tile has a menu of its own (its class may override the file tile's): only the zone items are added, the Options filtering is not.
static id (*oldDesktopTileMenu)(id, SEL, unsigned long);
static id desktopTileMenu(id self, SEL _cmd, unsigned long options) {
    id menu = oldDesktopTileMenu(self, _cmd, options);
    if (groups.count) @try { addZoneItems(menu, self); } @catch (id exception) { os_log_error(groupsLog(), "groups: Finder's zone items threw %{public}@", exception); }
    return menu;
}
/// The app tiles' menus, each class's own createMenu: hooked once (the spacer's is another method).
static void watchTileMenus(void) {
    if (!oldFileTileMenu) {
        Method method = class_getInstanceMethod(objc_getClass("DOCKFileTile"), sel_registerName("createMenu:"));
        if (method && !strcmp(method_getTypeEncoding(method), "@24@0:8Q16")) oldFileTileMenu = (void *)method_setImplementation(method, (IMP)fileTileMenu);
    }
    if (!oldProcessTileMenu) {
        Method method = class_getInstanceMethod(objc_getClass("DOCKProcessTile"), sel_registerName("createMenu:"));
        if (method && !strcmp(method_getTypeEncoding(method), "@24@0:8Q16")) oldProcessTileMenu = (void *)method_setImplementation(method, (IMP)processTileMenu);
    }
    // Only a class with a method of its own is hooked (an inherited one is the file tile's, already hooked).
    Class desktop = objc_getClass("DOCKDesktopTile");
    SEL create = sel_registerName("createMenu:");
    Method own = desktop ? class_getInstanceMethod(desktop, create) : NULL;
    if (!oldDesktopTileMenu && own && own != class_getInstanceMethod(objc_getClass("DOCKFileTile"), create)
        && !strcmp(method_getTypeEncoding(own), "@24@0:8Q16"))
        oldDesktopTileMenu = (void *)method_setImplementation(own, (IMP)desktopTileMenu);
}

/// Puts a line in the floor for each spacer. Where the Dock's own line stands tells the line's height and place in the floor.
static void drawLines(PaneFlipBarGroups *state) {
    id bar = state->bar;
    if (state->editing) return drawEditor(state);
    if (state->leaving) return;
    drawToolbar(state);
    PaneFlipLineFollower *follower = state->follower;
    if (!dockGlobals || ![CALayer instancesRespondToSelector:sel_registerName("setMaterialControl:appearance:")]) return;
    id window = send0(bar, "dockWindow");
    CALayer *root = [window respondsToSelector:sel_registerName("layer")] ? send0(window, "layer") : nil;
    CALayer *floor = nil, *template = nil;
    for (CALayer *candidate in [root.sublayers copy])
        if ([NSStringFromClass([candidate class]) containsString:@"Floor"])
            // Ours look like the Dock's own: taken for it, every line would be made again.
            for (CALayer *line in [candidate.sublayers copy]) if (isLine(line) && (!follower || [follower.lines indexOfObjectIdenticalTo:line] == NSNotFound) && line != state->toolbar.line && line != state->endbar.line) { floor = candidate; template = line; }
    if (!template || follower.template != template || follower.floor != floor) {
        removeLines(state);
        if (!template) return;
        follower = state->follower = [PaneFlipLineFollower new];
        follower.template = template;
        follower.textScale = scaleOfBar(bar);
        follower.floor = floor;
        follower.tileLayers = [NSMutableArray array];
        follower.lines = [NSMutableArray array];
        follower.texts = [NSMutableArray array];
        follower.runBands = [NSMutableArray array];
        for (CALayer *layer in @[floor, template]) {
            [layer addObserver:follower forKeyPath:@"position" options:0 context:NULL];
            [layer addObserver:follower forKeyPath:@"bounds" options:0 context:NULL];
        }
    }
    if (bar != dockBar) template.hidden = YES;
    dressHeads(state);
    NSMutableArray<CALayer *> *tiles = [NSMutableArray array];
    NSMutableArray<NSString *> *numbers = [NSMutableArray array];
    NSMutableArray<NSNumber *> *veils = [NSMutableArray array], *zones = [NSMutableArray array];
    for (NSUInteger i = 0; i < state->spacers.count && i < state->numbers.count; i++) {
        CALayer *tile = layerOfTile(state->spacers[i]);
        if (tile) { [tiles addObject:tile]; [numbers addObject:state->numbers[i]]; [zones addObject:state->zones[i]]; [veils addObject:@([state->veiled containsObject:state->spacers[i]])]; }
    }
    if (follower.hovered && [tiles indexOfObjectIdenticalTo:follower.hovered] == NSNotFound) [follower hover:nil pressed:NO];
    @synchronized (follower) { follower.zones = zones; }
    CALayer *finder = nil;
    for (id tile in tilesOf(bar)) if (isKind(tile, @"DOCKDesktopTile")) { finder = layerOfTile(tile); break; }
    follower.holeTile = finder;
    follower.endTile = layerOfTile(tailOf(state));
    [follower follow:tiles numbers:numbers veils:veils];
    if (groups.count) watchPointer();
}

/// The pointer is listened to while there are numbers: a number under it becomes a button, and a click on it (down and up, no drag between) tells the app the zone, or `allZones`.
static CFMachPortRef pointerTap;
static CFRunLoopSourceRef pointerSource;
static NSInteger pressedZone;
static CGPoint pressedAt;
/// Whether the pointer is over a bar, kept for the app as a notification's state: a scroll with no key held moves the layout there.
static int pointerToken;
static BOOL pointerOver;
/// Tells the app a code, through the open file and its notification.
static void tellApp(NSInteger code) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/open"];
    if ([[NSString stringWithFormat:@"%ld", (long)code] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]) notify_post("dev.paneflip.dockPayload.open");
}
/// The menu helper sends the chosen item back here, by its identifier: ours are the app's codes (DockMenu.swift keeps them), told to the app as the open file does.
extern unsigned int PaneFlipDockMenuHandles(unsigned int identifier);
extern unsigned int PaneFlipZoneMenuAction(unsigned int identifier);
static void (*oldMenuAction)(id, SEL, unsigned int, unsigned int);
static void menuAction(id self, SEL _cmd, unsigned int identifier, unsigned int modifiers) {
    if (PaneFlipDockMenuHandles(identifier)) { tellApp((NSInteger)(int32_t)identifier); return; }
    unsigned int zone = PaneFlipZoneMenuAction(identifier);
    if (zone) { if (zone == 1) notify_post("dev.paneflip.dockPayload.zoneAction"); return; }
    oldMenuAction(self, _cmd, identifier, modifiers);
}
static void watchMenuActions(void) {
    if (oldMenuAction) return;
    Class helper = objc_getClass("DockCore.MenuHelperClient");
    Method method = helper ? class_getInstanceMethod(helper, sel_registerName("menuActionWithIdentifier:modifiers:")) : NULL;
    if (method && !strcmp(method_getTypeEncoding(method), "v24@0:8I16I20")) oldMenuAction = (void *)method_setImplementation(method, (IMP)menuAction);
}
/// Opens System Settings, or brings a running one forward.
static void openSystemSettings(void) {
    NSURL *url = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:systemSettingsBundle];
    if (!url) return;
    NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
    configuration.activates = YES;
    [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:configuration completionHandler:nil];
}
static void pointerAt(CGEventType type, CGEventRef event) {
    CGPoint at = CGEventGetLocation(event);
    BOOL down = type == kCGEventLeftMouseDown && !(CGEventGetFlags(event) & kCGEventFlagMaskControl);
    if (quiet && hypot(at.x - quietAt.x, at.y - quietAt.y) >= 1) setQuiet(NO);
    if (type == kCGEventLeftMouseDragged && hypot(at.x - pressedAt.x, at.y - pressedAt.y) > 4) pressedZone = 0;
    // An icon (or anything else) dragged over a number is not a pointer on it.
    BOOL free = !dragging && (type != kCGEventLeftMouseDragged || pressedZone);
    NSInteger zone = 0;
    BOOL over = NO;
    for (PaneFlipBarGroups *state in states) {
        PaneFlipLineFollower *follower = state->follower;
        CALayer *tile = nil;
        NSInteger here = 0;
        CGRect display = CGDisplayBounds([[state->bar valueForKeyPath:@"display.identifier"] unsignedIntValue]);
        BOOL inBar = free && CGRectContainsPoint(display, at) && CGRectContainsPoint([[state->bar valueForKey:@"inBarRect"] rectValue], at);
        // A bar out of sight (it hides itself, or a full screen app does) may keep its rect: only the Dock's own flag says the pointer came onto it.
        if (inBar && [[state->bar valueForKey:@"myInBar"] boolValue]) over = YES;
        CGPoint onDisplay = CGPointMake(at.x - display.origin.x, CGRectGetMaxY(display) - at.y);
        for (PaneFlipToolbar *toolbar in buttonsOf(state)) {
            NSInteger button = inBar ? [toolbar buttonAt:onDisplay] : 0;
            if (button) zone = button;
            // A button whose window is open stays lit.
            BOOL lit = button != 0 || toolbarLit(toolbar);
            if (lit != toolbar.hovered) [toolbar hover:lit];
            [toolbar press:button && (down || (type == kCGEventLeftMouseDragged && button == pressedZone))];
        }
        if (!follower) continue;
        if (inBar) here = [follower zoneAt:onDisplay tile:&tile];
        if (here) zone = here;
        BOOL pressed = here && (down || (type == kCGEventLeftMouseDragged && here == pressedZone));
        if (tile != follower.hovered || (tile && type != kCGEventMouseMoved)) [follower hover:tile pressed:pressed];
    }
    if (over != pointerOver) notify_set_state(pointerToken, pointerOver = over);
    if (down) { pressedZone = zone; pressedAt = at; }
    if (type != kCGEventLeftMouseUp) return;
    if (zone && zone == pressedZone) {
        if (zone == systemSettingsButton) openSystemSettings();
        else {
            // The name would also lie over what an editor button opens.
            if (zone > closedAppsButton || editorButtons) { quietAt = at; setQuiet(YES); }
            // While the bar is too wide a click is not the zone's lasting choice, which counts again once there is room.
            for (PaneFlipBarGroups *state in states) {
                NSNumber *place = @(zone - closedAppsButton);
                if (!state->closedButtons[place]) continue;
                if (DockZoneClicked(place, state->opened, &state->clicked, state->tight)) break;
                arrangeNow();
                zone = pressedZone = 0;
                break;
            }
            if (zone) tellApp(zone);
        }
    }
    pressedZone = 0;
}
static CGEventRef pointerEvent(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) { if (pointerTap) CGEventTapEnable(pointerTap, true); }
    else @try { pointerAt(type, event); } @catch (id exception) { os_log_error(groupsLog(), "groups: pointer threw %{public}@", exception); }
    return event;
}
static void watchPointer(void) {
    if (pointerTap) return;
    pointerTap = CGEventTapCreate(kCGSessionEventTap, kCGTailAppendEventTap, kCGEventTapOptionListenOnly,
        CGEventMaskBit(kCGEventMouseMoved) | CGEventMaskBit(kCGEventLeftMouseDown) | CGEventMaskBit(kCGEventLeftMouseDragged) | CGEventMaskBit(kCGEventLeftMouseUp), pointerEvent, NULL);
    if (!pointerTap) return;
    pointerSource = CFMachPortCreateRunLoopSource(NULL, pointerTap, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), pointerSource, kCFRunLoopCommonModes);
}
static void unwatchPointer(void) {
    if (!pointerTap) return;
    CFRunLoopRemoveSource(CFRunLoopGetMain(), pointerSource, kCFRunLoopCommonModes);
    CFMachPortInvalidate(pointerTap);
    CFRelease(pointerSource);
    CFRelease(pointerTap);
    pointerTap = NULL;
    pointerSource = NULL;
}

/// The Dock writes its tiles' order, our spacers included, into its preferences when it ends: the app's end puts the order it found back first.
void DockZoneGroupsRevert(void) {
    DockOwnKeptOpen(NO);
    DockSlideBack();
    groups = @[];
    editorButtons = nil;
    if (hideFinderDot) setFinderDotHidden(NO);
    unwatchPointer();
    for (PaneFlipBarGroups *state in states) {
        @try { putBack(state); giveFinderDot(state->bar); }
        @catch (id exception) { os_log_error(groupsLog(), "groups: revert threw %{public}@", exception); }
    }
    os_log_info(groupsLog(), "groups: the app is gone, the Dock's order is back");
}

/// Runs `ready` once the Dock's bar holds the same tiles on three looks 0.1 s apart (they are made in a moment after the bar); also when the looks (at most `looks`)
/// or the Dock being unknown end it, as the fixed second did.
void DockZoneGroupsSlideAway(void) {
    id bar = findDockBar();
    if (bar) DockSlideAway([@[bar] arrayByAddingObjectsFromArray:DockBarsMade()]);
}
void DockZoneGroupsSlideBack(void) { DockSlideBack(); }
void DockZoneGroupsGoodbye(void) {
    goodbye = YES;
    id bar = findDockBar();
    // The Dock hides a bar with the pointer in it at once, with no slide (the PaneFlip button is clicked with the pointer there): that one is slid by hand, as the second bars are.
    NSMutableArray<NSNumber *> *byHand = [DockBarsDisplays() mutableCopy];
    BOOL pointerIn = NO;
    @try { pointerIn = bar && [[bar valueForKey:@"myInBar"] boolValue]; } @catch (id exception) {}
    if (pointerIn) {
        @try { [byHand addObject:[[bar valueForKey:@"display"] valueForKey:@"identifier"]]; } @catch (id exception) { pointerIn = NO; }
    }
    if (bar && !pointerIn) DockSlideAway(@[bar]);
    DockSlideAwayByHand(byHand);
    // The slide takes about a third of a second; then the windows go clear (no stale picture once the Dock is killed) and the app is told that the Dock may be restarted.
    // The note comes half a second after the windows went clear: a Dock killed sooner shows a stale picture of its bars for a moment.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ DockVeilWindows(); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ notify_post("dev.paneflip.dockPayload.slid"); });
}

static void whenTilesStand(int looks, NSUInteger before, int same, void (^ready)(void)) {
    id bar = findDockBar();
    static BOOL slid;
    if (bar && !slid) {
        // The Dock goes off the screen while its tiles are arranged, and comes back once, in the reveal below (ready is reached even
        // when the tiles never stand: the looks run out). Sliding it back here as well showed it before it was arranged.
        slid = YES;
        DockZoneGroupsSlideAway();
    }
    NSUInteger count = bar ? [tilesOf(bar) count] : 0;
    same = count > 0 && count == before ? same + 1 : 0;
    if (same >= 2 || looks <= 0 || (checked && !bar)) { ready(); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ whenTilesStand(looks - 1, count, same, ready); });
}

void DockZoneGroupsStart(void) {
    states = [NSMutableArray array];
    watchMenuActions();
    static int groupsToken;
    notify_register_check("dev.paneflip.dockPayload.pointer", &pointerToken);
    notify_set_state(pointerToken, 0);   // the last Dock may have ended with the pointer over it
    notify_register_dispatch("dev.paneflip.dockPayload.groups", &groupsToken, dispatch_get_main_queue(), ^(int token) {
        readGroups();
        readSettings();
        arrangeNow();
    });
    static int editorToken;
    notify_register_dispatch("dev.paneflip.dockPayload.editor", &editorToken, dispatch_get_main_queue(), ^(int token) {
        readEditor();
        arrangeNow();
    });
    static int lightsToken;
    notify_register_dispatch("dev.paneflip.dockPayload.lights", &lightsToken, dispatch_get_main_queue(), ^(int token) {
        if (goodbye) return;
        readLights();
        for (PaneFlipBarGroups *state in states)
            @try { [state->follower lightsChanged]; }
            @catch (id exception) { os_log_error(groupsLog(), "groups: lights threw %{public}@", exception); }
    });
    static int dotToken;
    static BOOL tilesThere;
    void (^readDot)(int) = ^(int token) {
        // Not before the Dock has its bar: the first look for it is kept.
        if (!tilesThere) return;
        uint64_t hide = 0;
        notify_get_state(dotToken, &hide);
        BOOL before = hideFinderDot;
        @try {
            setFinderDotHidden(hide != 0);
            if (hideFinderDot != before) arrangeFor(@"com.apple.finder");
        }
        @catch (id exception) { os_log_error(groupsLog(), "groups: Finder's dot threw %{public}@", exception); }
    };
    notify_register_dispatch("dev.paneflip.dockPayload.finderDot", &dotToken, dispatch_get_main_queue(), readDot);
    // The lines are dressed by the Dock's look (light or dark): dress them again when it changes, once the Dock has taken it.
    [[NSDistributedNotificationCenter defaultCenter] addObserverForName:@"AppleInterfaceThemeChangedNotification" object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        void (^dress)(void) = ^{ for (PaneFlipBarGroups *state in states) { [state->follower dress]; for (PaneFlipToolbar *button in buttonsOf(state)) [button dress]; } };
        dress();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), dress);
    }];
    readGroups();
    readSettings();
    readEditor();
    readLights();
    // System Settings quits with its window, so running is open: read once, then from the workspace's own notes (no polling).
    systemSettingsOpen = [NSRunningApplication runningApplicationsWithBundleIdentifier:systemSettingsBundle].count != 0;
    NSNotificationCenter *workspaceNotes = NSWorkspace.sharedWorkspace.notificationCenter;
    for (NSString *name in @[NSWorkspaceDidLaunchApplicationNotification, NSWorkspaceDidTerminateApplicationNotification])
        [workspaceNotes addObserverForName:name object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
            if (![app.bundleIdentifier isEqualToString:systemSettingsBundle]) return;
            systemSettingsOpen = [note.name isEqualToString:NSWorkspaceDidLaunchApplicationNotification];
            syncToolbarHover();
        }];
    // A Dock that has just started has no bar or tiles yet (the payload goes in as the Dock stands): arranged as soon as they are all there.
    whenTilesStand(200, 0, 0, ^{
        tilesThere = YES;
        readDot(0);
        arrangeNow();
        DockZoneGroupsSlideAway();   // a second bar made by the arrangement goes with the others
        // The Dock has been kept out of sight until now (`PaneFlipDockPreload`): slid back once its tiles have moved to their places.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            DockSlideBack();
            notify_post("dev.paneflip.dockPayload.reveal");
        });
    });
    if (!oldCanRemove) {
        Method method = class_getInstanceMethod(objc_getClass("DragController"), sel_registerName("internalDragCanRemove"));
        if (method) oldCanRemove = (void *)method_setImplementation(method, (IMP)canRemove);
    }
}
