#import <XCTest/XCTest.h>
#import "DockOwnKeptEntries.h"

@interface DockOwnKeptEntriesTests : XCTestCase
@end

@implementation DockOwnKeptEntriesTests

- (void)testSpacersAndCopiesAreNotKept {
    NSDictionary *mail = @{@"tile-type": @"file-tile", @"tile-data": @{@"bundle-identifier": @"a.mail"}};
    NSDictionary *notes = @{@"tile-type": @"file-tile", @"tile-data": @{@"bundle-identifier": @"a.notes"}};
    NSArray *tiles = @[@{@"tile-type": @"small-spacer-tile"}, mail, @{@"tile-type": @"spacer-tile"}, notes, mail];
    XCTAssertEqualObjects(DockOwnKeptEntries(tiles), (@[mail, notes]));
}

@end
