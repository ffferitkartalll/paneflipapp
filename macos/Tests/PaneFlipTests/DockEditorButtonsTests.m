#import <XCTest/XCTest.h>
#import "DockEditorButtons.h"

@interface DockEditorButtonsTests : XCTestCase
@end

@implementation DockEditorButtonsTests

- (void)testItReadsTheDisplayAndTheButtons {
    NSString *display = nil;
    NSArray *buttons = DockEditorButtons(@"D1\n-21 0 arrow.uturn.backward Undo\n-33 0 | \n-31 1 checkmark Apply it now\n", &display);
    XCTAssertEqualObjects(display, @"D1");
    XCTAssertEqualObjects(buttons, (@[@[@(-21), @NO, @"arrow.uturn.backward", @"Undo"], @[@(-33), @NO, @"|", @""], @[@(-31), @YES, @"checkmark", @"Apply it now"]]));
}

- (void)testWithoutAFileOrWithoutButtonsNoEditorIsOpen {
    for (NSString *text in @[@"", @"D1\n", @"\n-21 1 0 xmark Close\n", @"D1\nbroken\n"]) {
        NSString *display = @"before";
        XCTAssertNil(DockEditorButtons(text, &display));
        XCTAssertNil(display);
    }
    NSString *display = @"before";
    XCTAssertNil(DockEditorButtons(nil, &display));
    XCTAssertNil(display);
}

@end
