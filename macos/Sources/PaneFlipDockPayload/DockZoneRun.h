#import <Foundation/Foundation.h>

/// The run of shown heads that begins at `index`: NO when `index` is not shown or is not the first of its run;
/// `last` is the last index of the run (it is not written when NO).
static inline BOOL DockZoneRun(const BOOL *shown, NSUInteger count, NSUInteger index, NSUInteger *last) {
    if (!shown || index >= count || !shown[index] || (index > 0 && shown[index - 1])) return NO;
    NSUInteger end = index;
    while (end + 1 < count && shown[end + 1]) end++;
    if (last) *last = end;
    return YES;
}
