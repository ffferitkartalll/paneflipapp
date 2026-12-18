#import <XCTest/XCTest.h>
#import "DockParkedTile.h"

@interface DockParkedTileTests : XCTestCase
@end

@implementation DockParkedTileTests

- (void)testOnlyTheParkedTileItselfComesBackForTheAppsTile {
    id parked = [NSObject new], copy = [NSObject new];
    NSMutableDictionary<NSString *, id> *hidden = [@{@"app": parked} mutableCopy];
    XCTAssertNil(DockParkedTileTaken(hidden, @"app", copy));
    XCTAssertEqual(hidden[@"app"], parked);
    XCTAssertEqual(DockParkedTileTaken(hidden, @"app", parked), parked);
    XCTAssertNil(hidden[@"app"]);
}

- (void)testATileStandingInTheBarLetsTheParkedOneGo {
    id parked = [NSObject new], standing = [NSObject new];
    NSMutableDictionary<NSString *, id> *hidden = [@{@"app": parked} mutableCopy];
    DockParkedTileStanding(hidden, @"app", standing);
    XCTAssertNil(hidden[@"app"]);
}

- (void)testWithoutATileInTheBarTheParkedOneStays {
    id parked = [NSObject new];
    NSMutableDictionary<NSString *, id> *hidden = [@{@"app": parked} mutableCopy];
    DockParkedTileStanding(hidden, @"app", nil);
    XCTAssertEqual(hidden[@"app"], parked);
}

@end
