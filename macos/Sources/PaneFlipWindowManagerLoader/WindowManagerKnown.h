#import <Foundation/Foundation.h>
#import <string.h>
#import "WindowManagerBuild.h"

// What the loader's hooks were made for. The app reads it too: it does not run on anything else (`Permission.macOSVersion`).

/// The build of the WindowManager with this LC_UUID; NULL when it is none of them.
static inline const WindowManagerBuild *WindowManagerBuildWith(const uint8_t *uuid) {
    for (size_t k = 0; k < sizeof(windowManagerBuilds) / sizeof(*windowManagerBuilds); k++)
        if (!memcmp(uuid, windowManagerBuilds[k].uuid, 16)) return &windowManagerBuilds[k];
    return NULL;
}

// The first instructions of the two SkyLight functions the loader writes into: `SLSTransactionSetGlobalVisibleWindowList` and
// `SLSTransactionSetMenuBarSystemOverrideAlpha`.
static const uint32_t visibleListStart[2] = {0xd503237f, 0xa9be4ff4};
static const uint32_t menuBarStart[3] = {0xd503237f, 0x6dbd23e9, 0xa9014ff4};

/// Whether two functions start as those two do.
static inline BOOL SkyLightStartsAreKnown(const void *visibleList, const void *menuBar) {
    return !memcmp(visibleList, visibleListStart, sizeof(visibleListStart)) && !memcmp(menuBar, menuBarStart, sizeof(menuBarStart));
}
