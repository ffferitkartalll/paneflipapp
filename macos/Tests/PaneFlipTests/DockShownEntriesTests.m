#import <XCTest/XCTest.h>
#import "DockShownEntries.h"
#import "DockTooWide.h"

@interface DockShownEntriesTests : XCTestCase
@end

@implementation DockShownEntriesTests {
    /// What the payload keeps of a bar.
    NSMutableSet<NSNumber *> *opened;
    NSNumber *clicked;
    BOOL tight;
}

- (void)setUp { opened = [NSMutableSet set]; }

static NSArray *entry(NSInteger zone, BOOL copy, NSString *bundle, BOOL hidden) { return @[@(zone), @(copy), bundle, @"main", @(zone).stringValue, @(hidden)]; }
/// The entry of a zone's button for its apps that do not run.
static NSArray *button(NSInteger zone, BOOL hidden, NSArray<NSString *> *closed) { return [entry(zone, NO, @"", hidden) arrayByAddingObject:closed]; }
static NSArray *shown(NSArray *groups) { return DockShownEntries(groups, @"main", ^BOOL(NSString *bundle) { return [bundle hasPrefix:@"runs"]; }, ^BOOL(NSArray *entry) { return [entry[5] boolValue]; }); }

- (void)testAZoneShowsItsClosedAppsAfterItsButton {
    NSArray *groups = @[entry(1, NO, @"ended", NO), entry(1, NO, @"runs", NO), entry(1, NO, @"other", NO), entry(1, NO, @"runs2", NO)];
    XCTAssertEqualObjects(shown(groups), (@[groups[1], groups[3], button(1, NO, @[@"ended", @"other"]), groups[0], groups[2]]));
}

- (void)testAZoneThatHidesThemKeepsItsRunningAppsAndTheButton {
    NSArray *groups = @[entry(1, NO, @"ended", YES), entry(1, NO, @"runs", YES), entry(1, NO, @"other", YES), entry(2, NO, @"third", NO)];
    XCTAssertEqualObjects(shown(groups), (@[groups[1], button(1, YES, @[@"ended", @"other"]), button(2, NO, @[@"third"]), groups[3]]));
}

- (void)testAZoneWithoutAClosedAppHasNoButton {
    NSArray *groups = @[entry(1, NO, @"runs", YES), entry(2, NO, @"-", YES), entry(3, NO, @"runs2", NO)];
    XCTAssertEqualObjects(shown(groups), groups);
}

- (void)testAnAppHiddenInItsFirstZoneHasItsOwnTileInTheNext {
    NSArray *groups = @[entry(1, NO, @"ended", YES), entry(2, YES, @"ended", NO), entry(3, YES, @"ended", NO)];
    XCTAssertEqualObjects(shown(groups), (@[button(1, YES, @[@"ended"]), button(2, NO, @[@"ended"]), entry(2, NO, @"ended", NO), button(3, NO, @[@"ended"]), groups[2]]));
}

- (void)testOtherDisplaysAppsAreNotThere {
    NSArray *groups = @[@[@1, @NO, @"ended", @"other", @"1", @NO], entry(2, NO, @"runs", NO)];
    XCTAssertEqualObjects(shown(groups), @[groups[1]]);
}

/// How many icons of apps that do not run stand among these entries.
static NSUInteger closedIcons(NSArray<NSArray *> *entries) {
    NSUInteger icons = 0;
    for (NSArray *entry in entries) if (entry.count > 6 && ![entry[5] boolValue]) icons += [entry[6] count];
    return icons;
}
/// The bar with room for so many entries.
- (NSArray<NSArray *> *)fit:(NSArray *)groups room:(NSUInteger)room {
    return DockFittingEntries(groups, @"main", opened, &clicked, &tight, ^BOOL(NSString *bundle) { return [bundle hasPrefix:@"runs"]; }, ^BOOL(NSArray *entries) { return entries.count > room; });
}
- (BOOL)click:(NSInteger)zone { return DockZoneClicked(@(zone), opened, &clicked, tight); }

- (void)testAZoneShownByHandTakesThePlaceOfTheOthersOnceTheyDoNotFitTogether {
    NSArray *groups = @[entry(1, NO, @"a", NO), entry(1, NO, @"b", NO), entry(2, NO, @"c", NO), entry(3, NO, @"d", NO), entry(3, NO, @"e", NO)];
    NSArray *none = @[button(1, YES, @[@"a", @"b"]), button(2, YES, @[@"c"]), button(3, YES, @[@"d", @"e"])];
    XCTAssertEqualObjects([self fit:groups room:7], none, @"all of them are eight with the buttons");
    XCTAssertTrue(tight);
    // One zone after the other is shown: two of them fit.
    XCTAssertFalse([self click:1], @"not the user's lasting choice");
    XCTAssertEqualObjects(DockOpenZones([self fit:groups room:7]), [NSSet setWithObject:@1]);
    [self click:2];
    XCTAssertEqualObjects(DockOpenZones([self fit:groups room:7]), ([NSSet setWithObjects:@1, @2, nil]));
    // The third comes in their place.
    [self click:3];
    NSArray *third = @[none[0], none[1], button(3, NO, @[@"d", @"e"]), groups[3], groups[4]];
    XCTAssertEqualObjects([self fit:groups room:7], third);
    XCTAssertEqualObjects([self fit:groups room:7], third, @"arranged again it stays");
    [self click:1];
    XCTAssertEqualObjects(DockOpenZones([self fit:groups room:7]), ([NSSet setWithObjects:@1, @3, nil]), @"and one that fits comes in beside it");
    // Something else needs the room: that hides them all.
    XCTAssertEqualObjects([self fit:groups room:4], none);
    [self click:2];
    XCTAssertEqualObjects(DockOpenZones([self fit:groups room:4]), [NSSet setWithObject:@2]);
    [self click:2];
    XCTAssertEqualObjects([self fit:groups room:4], none, @"the second click hides them");
    // There is room for all again: every zone is as the user set it.
    XCTAssertEqual(closedIcons([self fit:groups room:8]), 5);
    XCTAssertFalse(tight);
}

- (void)testAZoneThatDoesNotFitEvenAloneChangesNothing {
    NSArray *groups = @[entry(1, NO, @"a", NO), entry(2, NO, @"b", NO), entry(2, NO, @"c", NO), entry(2, NO, @"d", NO)];
    [self fit:groups room:4];
    [self click:1];
    NSArray *first = [self fit:groups room:4];
    XCTAssertEqualObjects(DockOpenZones(first), [NSSet setWithObject:@1]);
    [self click:2];
    XCTAssertEqualObjects([self fit:groups room:4], first);
    XCTAssertEqualObjects([self fit:groups room:4], first);
}

- (void)testTheClickThatMakesTheBarTooWideShowsItsZone {
    // The user has the third zone hidden, and there is room for the others.
    NSArray *others = @[entry(1, NO, @"a", NO), entry(1, NO, @"b", NO), entry(2, NO, @"c", NO)];
    NSArray *before = [others arrayByAddingObjectsFromArray:@[entry(3, NO, @"d", YES), entry(3, NO, @"e", YES)]];
    NSArray *after = [others arrayByAddingObjectsFromArray:@[entry(3, NO, @"d", NO), entry(3, NO, @"e", NO)]];
    NSArray *stood = [self fit:before room:6];
    XCTAssertFalse(tight);
    XCTAssertTrue([self click:3], @"the user's lasting choice, which the app writes into the file");
    XCTAssertEqualObjects([self fit:before room:6], stood, @"arranged for another reason before the file has it");
    XCTAssertEqualObjects(DockOpenZones([self fit:after room:6]), [NSSet setWithObject:@3]);
    XCTAssertTrue(tight);
    // With no room for that zone alone the others stay.
    [self fit:before room:6];
    [self click:3];
    NSArray *large = [after arrayByAddingObjectsFromArray:@[entry(3, NO, @"f", NO), entry(3, NO, @"g", NO)]];
    XCTAssertEqualObjects(DockOpenZones([self fit:large room:6]), ([NSSet setWithObjects:@1, @2, nil]));
}

- (void)testIconsThatComeWaitForThoseThatGo {
    NSArray *groups = @[entry(1, NO, @"both", NO), entry(1, NO, @"a", NO), entry(2, NO, @"b", NO), entry(3, YES, @"both", NO)];
    BOOL (^runs)(NSString *) = ^BOOL(NSString *bundle) { return NO; };
    NSArray<NSArray *> *(^with)(NSSet *) = ^NSArray *(NSSet *open) { return DockEntriesWithOpen(groups, @"main", open, runs); };
    NSArray<NSArray *> *(^between)(NSSet *, NSSet *) = ^NSArray *(NSSet *before, NSSet *after) { return DockEntriesBetween(with(before), with(after), groups, @"main", runs); };
    NSSet *none = [NSSet set], *first = [NSSet setWithObject:@1], *third = [NSSet setWithObject:@3], *all = [NSSet setWithObjects:@1, @2, @3, nil];
    // Hidden in both zones until its tile has left the first, the app in both grows in the third.
    XCTAssertEqualObjects(between(first, third), with(none));
    XCTAssertEqualObjects(between(all, third), with(third), @"what is only to go is hidden at once");
    XCTAssertEqualObjects(between(none, third), with(none));
}

- (void)testTheSecondOfTwoQuickClicksTakesTheFirstBack {
    NSArray *groups = @[entry(1, NO, @"a", NO), entry(1, NO, @"b", NO), entry(2, NO, @"c", YES)];
    [self fit:groups room:4];
    // Both before the app has written the first.
    [self click:2];
    [self click:2];
    XCTAssertEqual(closedIcons([self fit:groups room:3]), 0, @"what takes the room later shows no zone for them");
}

- (void)testAnotherLayoutThatDoesNotFitHidesThemInAllItsZones {
    [self fit:@[entry(1, NO, @"a", NO), entry(2, NO, @"b", YES)] room:3];
    XCTAssertEqual(closedIcons([self fit:@[entry(1, NO, @"c", NO), entry(2, NO, @"d", NO), entry(2, NO, @"e", NO)] room:3]), 0);
}

/// A long walk through what can happen to a bar: clicks on the zones' buttons, apps that start and end, tiles that come and go up to four at once, other icon sizes and displays, and a start with the zones shown or hidden.
- (void)testNoStepLeavesIconsThatDoNotFitOrMakesTheDockLower {
    NSArray<NSArray<NSString *> *> *zones = @[@[@"a", @"b", @"both"], @[@"c", @"d", @"e", @"f", @"g", @"h"], @[@"i", @"both", @"j", @"k"]];
    NSArray<NSNumber *> *sizes = @[@32, @46, @64], *displays = @[@1280, @1680, @2560];
    NSMutableSet<NSString *> *running = [NSMutableSet set];
    NSMutableSet<NSNumber *> *hides = [NSMutableSet set];
    __block NSUInteger others = 8;
    __block CGFloat size = 46, display = 1680;
    CGFloat (^units)(NSArray *) = ^CGFloat(NSArray<NSArray *> *entries) {
        CGFloat units = 2.9 + others + 0.86 * zones.count;
        for (NSArray *entry in entries) units += entry.count > 6 ? 0.7 : 1;
        return units;
    };
    BOOL (^tooWide)(NSArray *) = ^BOOL(NSArray *entries) { return DockTooWide(units(entries), size, display); };
    BOOL (^runs)(NSString *) = ^BOOL(NSString *bundle) { return [running containsObject:bundle]; };
    /// What the Dock compares with its limit while the bar is so many tiles wide, with so many icons that are to go.
    BOOL (^keepsHeight)(CGFloat, NSUInteger) = ^BOOL(CGFloat tiles, NSUInteger spare) {
        CGFloat tile = size + (size > 47 ? 4 : 2);
        return DockWidthToFit((tiles + 2) * tile, tile, display, spare) <= display + 12;
    };
    NSArray<NSArray *> *(^groups)(void) = ^NSArray *{
        NSMutableArray<NSArray *> *groups = [NSMutableArray array];
        for (NSUInteger zone = 1; zone <= zones.count; zone++)
            for (NSString *app in zones[zone - 1]) [groups addObject:entry(zone, zone == 3 && [app isEqualToString:@"both"], app, [hides containsObject:@(zone)])];
        return groups;
    };
    NSArray<NSArray *> *(^arrange)(void) = ^NSArray *{ return DockFittingEntries(groups(), @"main", self->opened, &self->clicked, &self->tight, runs, tooWide); };
    NSArray<NSArray *> *stands = arrange();
    NSUInteger tightSteps = 0, places = 0, refused = 0;
    srand48(1);
    for (int step = 0; step < 5000; step++) {
        NSUInteger pick = (NSUInteger)(drand48() * 100), any = (NSUInteger)(drand48() * 1000);
        NSArray<NSArray *> *before = stands;
        NSNumber *shows = nil, *hidden = nil;
        BOOL wasTight = tight, starts = NO;
        if (pick < 60) {
            NSNumber *zone = @(any % zones.count + 1);
            BOOL there = NO;
            for (NSArray *entry in stands) if (entry.count > 6 && [entry[0] isEqual:zone]) there = YES;
            if (!there) continue;
            if ([DockOpenZones(stands) containsObject:zone]) hidden = zone; else shows = zone;
            if (DockZoneClicked(zone, opened, &clicked, tight)) {
                // The app writes the user's choice; the bar may be arranged for another reason before.
                if (any % 2) XCTAssertEqualObjects(arrange(), stands);
                if (shows) [hides removeObject:zone]; else [hides addObject:zone];
            }
        } else if (pick < 70) {
            NSArray *apps = zones[any % zones.count];
            NSString *app = apps[any / 10 % apps.count];
            if ([running containsObject:app]) [running removeObject:app]; else [running addObject:app];
        } else if (pick < 90) {
            NSUInteger tiles = any % 4 + 1;
            others = any % 2 ? MIN(others + tiles, 16) : others - MIN(others, tiles);
            // Until the bar is arranged the Dock lays the new tiles out beside the icons that are to go.
            if (!DockTooWide(units(stands) - closedIcons(stands), size, display)) XCTAssertTrue(keepsHeight(units(stands), closedIcons(stands)), @"step %d: the Dock gets lower for a moment", step);
        } else if (pick < 94) size = [sizes[any % 3] doubleValue];
        else if (pick < 98) display = [displays[any % 3] doubleValue];
        else {
            starts = YES;
            [hides removeAllObjects]; [opened removeAllObjects];
            if (any % 2) [hides addObjectsFromArray:@[@1, @2, @3]];
            tight = NO;
        }
        stands = arrange();
        NSSet *open = DockOpenZones(stands);
        NSMutableSet *was = DockOpenZones(before);
        XCTAssertTrue(!open.count || !tooWide(stands), @"step %d: icons that do not fit stay", step);
        NSArray *set = DockShownEntries(groups(), @"main", runs, ^BOOL(NSArray *entry) { return [entry[5] boolValue]; });
        XCTAssertEqual(tight, tooWide(set));
        if (!tight) XCTAssertEqualObjects(stands, set, @"step %d: with room for all every zone is as the user set it", step);
        XCTAssertEqualObjects(arrange(), stands, @"step %d: arranged again with nothing new, the bar stays", step);
        if (shows) {
            NSArray *alone = DockEntriesWithOpen(groups(), @"main", [NSSet setWithObject:shows], runs), *together = DockEntriesWithOpen(groups(), @"main", [was setByAddingObject:shows], runs);
            if (tooWide(alone)) { XCTAssertEqualObjects(stands, before, @"step %d: a zone that does not fit even alone changes nothing", step); refused++; }
            else XCTAssertEqualObjects(open, tooWide(together) ? [NSSet setWithObject:shows] : [was setByAddingObject:shows], @"step %d: the clicked zone is shown, with the others if they fit", step);
            if (![was isSubsetOfSet:open]) places++;
        } else if (tight && !starts) {
            if (hidden) [was removeObject:hidden];
            BOOL stay = wasTight && !tooWide(DockEntriesWithOpen(groups(), @"main", was, runs));
            XCTAssertEqualObjects(open, stay ? was : [NSSet set], @"step %d: anything but a click to show a zone leaves the zones as they are or hides them all", step);
        }
        tightSteps += tight;
    }
    XCTAssertGreaterThan(tightSteps, 1000, @"the walk goes where it should");
    XCTAssertGreaterThan(places, 50);
    XCTAssertGreaterThan(refused, 100);
}

@end
