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

- (void)testOnlySpacersAreLeftOutOfTheKeptFolders {
    NSDictionary *folder = @{@"tile-type": @"directory-tile", @"tile-data": @{@"bundle-identifier": @"a.folder"}};
    NSArray *tiles = @[folder, @{@"tile-type": @"small-spacer-tile"}, folder];
    XCTAssertEqualObjects(DockOwnKeptWithoutSpacers(tiles), (@[folder, folder]));
}

- (void)testAKeptAppIsNotARecentOneToo {
    NSDictionary *mail = @{@"tile-type": @"file-tile", @"tile-data": @{@"bundle-identifier": @"a.mail"}};
    NSDictionary *notes = @{@"tile-type": @"file-tile", @"tile-data": @{@"bundle-identifier": @"a.notes"}};
    NSDictionary *unnamed = @{@"tile-type": @"file-tile", @"tile-data": @{}};
    XCTAssertEqualObjects(DockOwnKeptRecents(@[mail, unnamed, notes], @[@"a.mail"]), (@[unnamed, notes]));
}

- (void)testAnAppIsRecentOnce {
    NSDictionary *mail = @{@"tile-type": @"file-tile", @"tile-data": @{@"bundle-identifier": @"a.mail"}};
    NSDictionary *notes = @{@"tile-type": @"file-tile", @"tile-data": @{@"bundle-identifier": @"a.notes"}};
    XCTAssertEqualObjects(DockOwnKeptRecents(@[notes, mail, mail], @[]), (@[notes, mail]));
}

@end
