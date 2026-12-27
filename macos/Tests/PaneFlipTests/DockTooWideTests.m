#import <XCTest/XCTest.h>
#import "DockTooWide.h"

@interface DockTooWideTests : XCTestCase
@end

@implementation DockTooWideTests

- (void)testABarFitsUpToTheDocksOwnLimit {
    // 46 pt icons take 48 points each: 1692 / 48 is 35.25 tiles, two of which are the bar's own.
    XCTAssertFalse(DockTooWide(33.25, 46, 1680));
    XCTAssertTrue(DockTooWide(33.26, 46, 1680));
}

- (void)testADisplayThatIsGoneHidesNothing { XCTAssertFalse(DockTooWide(40, 46, 0)); }

- (void)testTheDockKeepsItsHeightWhileTheBarItselfFits {
    XCTAssertEqual(DockWidthToFit(1600, 48, 1680, 0), 1600);
    XCTAssertEqual(DockWidthToFit(1740, 48, 1680, 0), 1680);   // the bar is 1644 wide
    XCTAssertEqual(DockWidthToFit(1776, 48, 1680, 0), 1680);
    XCTAssertEqual(DockWidthToFit(1777, 48, 1680, 0), 1777);   // wider than the display: the Dock makes its icons smaller
    XCTAssertEqual(DockWidthToFit(1740, 48, 0, 0), 1740);
}

- (void)testIconsThatAreToGoDoNotMakeTheDockLower {
    XCTAssertEqual(DockWidthToFit(1884, 48, 1680, 3), 1680);   // three windows minimized at once, three icons to go
    XCTAssertEqual(DockWidthToFit(1921, 48, 1680, 3), 1921);   // without them it is still wider than the display
    XCTAssertEqual(DockWidthToFit(1600, 48, 1680, 3), 1600);
    XCTAssertEqual(DockWidthToFit(1884, 48, 0, 3), 1884);
}

- (void)testLargerIconsHaveLargerInsets {
    XCTAssertFalse(DockTooWide(10, 48, 612));   // 12 * 52 = 624
    XCTAssertTrue(DockTooWide(10, 48, 611));
    XCTAssertFalse(DockTooWide(8, 128, 1328));  // 10 * 134 = 1340
    XCTAssertTrue(DockTooWide(8, 128, 1327));
}

@end
