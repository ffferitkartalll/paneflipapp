#import <XCTest/XCTest.h>
#include "DockRoomWidth.h"

@interface DockRoomWidthTests : XCTestCase
@end

@implementation DockRoomWidthTests

- (void)testAnEmptyZoneHasItsRoom {
    float widths[] = {1, 0.86, 1, 0.86, 1};
    XCTAssertEqual(DockRoomWidth("thrht", widths, 5, 2), 1);
}

- (void)testThePlaceTheDockOpensTakesTheRoomOnEitherSide {
    float widths[] = {0.86, 1, 1, 0.86};
    XCTAssertEqual(DockRoomWidth("htrh", widths, 4, 2), 0);
    XCTAssertEqual(DockRoomWidth("hrth", widths, 4, 1), 0);
}

- (void)testAPlaceThatIsStillOpeningTakesAsMuchAsItHas {
    float widths[] = {0.86, 1, 0.25};
    XCTAssertEqualWithAccuracy(DockRoomWidth("hrt", widths, 3, 1), 0.75, 0.001);
}

- (void)testAPlaceInAnotherZoneLeavesTheRoom {
    float widths[] = {0.86, 1, 0.86, 1, 0.86, 1};
    XCTAssertEqual(DockRoomWidth("hthrht", widths, 6, 3), 1);
}

- (void)testThePlaceBeforeTheFirstHeadIsTheFirstZones {
    float widths[] = {1, 0.86, 1, 0.86};
    XCTAssertEqual(DockRoomWidth("dhrh", widths, 4, 2), 0);
    XCTAssertEqual(DockRoomWidth("thrh", widths, 4, 2), 1);
    float later[] = {1, 0.86, 1, 0.86, 1};
    XCTAssertEqual(DockRoomWidth("dhthr", later, 5, 4), 1);
}

- (void)testTheLastZoneEndsWithTheBar {
    float widths[] = {0.86, 1, 1};
    XCTAssertEqual(DockRoomWidth("hrt", widths, 3, 1), 0);
}

- (void)testTheEndTileLeavesTheLastZonesRoomItsWidth {
    float widths[] = {0.86, 1, 0.86};
    XCTAssertEqual(DockRoomWidth("hrh", widths, 3, 1), 1);
}

@end
