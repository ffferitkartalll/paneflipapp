#import <XCTest/XCTest.h>
#include "DockHeadCentre.h"

@interface DockHeadCentreTests : XCTestCase
@end

@implementation DockHeadCentreTests

- (void)testBeforeAnIconItStandsByTheIcon {
    // The next line of the Dock is at least a head and an icon away, or there is none.
    XCTAssertEqualWithAccuracy(DockHeadCentre(100, 50, 100 + 50 * 2), 122, 0.001);
    XCTAssertEqualWithAccuracy(DockHeadCentre(100, 50, INFINITY), 122, 0.001);
}

- (void)testBeforeTheDocksLineItStandsMidway {
    XCTAssertEqualWithAccuracy(DockHeadCentre(100, 50, 150), 125, 0.001);
    XCTAssertEqualWithAccuracy(DockHeadCentre(100, 50, 140), 120, 0.001);
}

- (void)testItDoesNotJumpWhileAnIconsPlaceOpensOrCloses {
    double last = DockHeadCentre(100, 50, 150);
    for (double dockLine = 150; dockLine <= 210; dockLine += 0.5) {
        double now = DockHeadCentre(100, 50, dockLine);
        XCTAssertLessThan(fabs(now - last), 0.5);
        last = now;
    }
    XCTAssertEqualWithAccuracy(last, 122, 0.001);
}

@end
