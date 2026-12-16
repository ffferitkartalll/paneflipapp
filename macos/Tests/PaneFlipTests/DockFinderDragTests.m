#import <XCTest/XCTest.h>
#include "DockFinderDrag.h"

// As the Dock's Tile has them: one-bit fields in the byte after the isa, the drag's the seventh.
@interface DockFinderDragTile : NSObject {
@public
    unsigned _a:1, _b:1, _c:1, _d:1, _e:1, _f:1, _canBeDragged:1, _h:1;
}
@end
@implementation DockFinderDragTile
@end

@interface DockFinderDragTests : XCTestCase
@end

@implementation DockFinderDragTests

- (void)testItTurnsTheDragBitOnAndOffAndLeavesTheOthers {
    DockFinderDragTile *tile = [DockFinderDragTile new];
    tile->_a = 1; tile->_h = 1;
    DockFinderDrag(tile, YES);
    XCTAssertTrue(tile->_canBeDragged);
    XCTAssertTrue(tile->_a && tile->_h && !tile->_b && !tile->_f);
    DockFinderDrag(tile, NO);
    XCTAssertFalse(tile->_canBeDragged);
    XCTAssertTrue(tile->_a && tile->_h);
}

- (void)testAnObjectWithoutTheBitIsLeftAlone {
    DockFinderDrag([NSObject new], YES);
}

@end
