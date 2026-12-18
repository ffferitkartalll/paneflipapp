// Loaded into every Dock that starts while the app runs (`DockPreloadJob`), before its `main`: the Dock's lists are PaneFlip's from its first read.
#import "DockOwnKept.h"
#import <libproc.h>

/// Whether the app that asked runs: its process and executable, as the payload's owner file names them.
static BOOL ownerAlive(void) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/owner"];
    NSArray<NSString *> *lines = [[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"];
    char actual[PROC_PIDPATHINFO_MAXSIZE] = {0}, running[PATH_MAX] = {0}, named[PATH_MAX] = {0};
    return lines.count > 1 && proc_pidpath(lines[0].intValue, actual, sizeof(actual)) > 0 && realpath(actual, running)
        && realpath(lines[1].fileSystemRepresentation, named) && strcmp(running, named) == 0;
}

__attribute__((constructor)) static void preload(void) {
    if (strcmp(getprogname(), "Dock")) return;
    unsetenv("DYLD_INSERT_LIBRARIES");   // not for what the Dock starts: this file is arm64e only
    @autoreleasepool { if (ownerAlive()) DockOwnKeptRedirect(); }
}
