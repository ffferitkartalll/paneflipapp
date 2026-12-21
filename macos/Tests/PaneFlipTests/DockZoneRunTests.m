#import <XCTest/XCTest.h>
#include "DockZoneRun.h"

@interface DockZoneRunTests : XCTestCase
@end

@implementation DockZoneRunTests

- (void)testOneRunGivesItsFirstAndLast {
    BOOL shown[] = {NO, YES, YES, YES, NO};
    NSUInteger last = 0;
    XCTAssertTrue(DockZoneRun(shown, 5, 1, &last));
    XCTAssertEqual(last, 3);
    XCTAssertFalse(DockZoneRun(shown, 5, 2, &last));
    XCTAssertFalse(DockZoneRun(shown, 5, 3, &last));
}

- (void)testEachRunOfSeveralIsItsOwn {
    BOOL shown[] = {YES, NO, YES, YES, NO, YES};
    NSUInteger last = 0;
    XCTAssertTrue(DockZoneRun(shown, 6, 0, &last));
    XCTAssertEqual(last, 0);
    XCTAssertTrue(DockZoneRun(shown, 6, 2, &last));
    XCTAssertEqual(last, 3);
    XCTAssertTrue(DockZoneRun(shown, 6, 5, &last));
    XCTAssertEqual(last, 5);
}

- (void)testNothingShownHasNoRun {
    BOOL shown[] = {NO, NO};
    NSUInteger last = 0;
    XCTAssertFalse(DockZoneRun(shown, 2, 0, &last));
    XCTAssertFalse(DockZoneRun(shown, 2, 1, &last));
}

@end
