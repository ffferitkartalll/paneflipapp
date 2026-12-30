#import <Foundation/Foundation.h>

/// The layout editor's buttons as the app's `editor` file has them: the display's UUID on the first line, then one line for each button, "code enabled symbol title" (`DockEditorButton.text`).
/// A separator has the symbol "|" and no title. Gives @[code, enabled, symbol, title] for each and the display in `display`; nil (no display) when no editor is open.
static inline NSArray<NSArray *> *DockEditorButtons(NSString *text, NSString *__autoreleasing *display) {
    NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"];
    NSMutableArray<NSArray *> *buttons = [NSMutableArray array];
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSArray<NSString *> *words = [lines[i] componentsSeparatedByString:@" "];
        if (words.count < 4 || !words[0].integerValue) continue;
        [buttons addObject:@[@(words[0].integerValue), @(words[1].integerValue != 0), words[2], [[words subarrayWithRange:NSMakeRange(3, words.count - 3)] componentsJoinedByString:@" "]]];
    }
    BOOL open = buttons.count && lines[0].length;
    *display = open ? lines[0] : nil;
    return open ? buttons : nil;
}
