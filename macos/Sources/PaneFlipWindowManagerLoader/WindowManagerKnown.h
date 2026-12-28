#import <Foundation/Foundation.h>
#import <string.h>

// What the loader's hooks were made for. The app reads it too: it does not run on anything else (`Permission.macOSVersion`).

// The arm64e slice of WindowManager of macOS 26C62: every offset in the loader is of this binary.
static const uint8_t windowManagerUUID[16] = {0x4E, 0x9F, 0xE2, 0x32, 0xB2, 0xEF, 0x3D, 0x5E, 0x8E, 0x41, 0x10, 0x26, 0xE6, 0x5C, 0x26, 0x8B};

/// Whether a WindowManager with this LC_UUID is the one above.
static inline BOOL WindowManagerUUIDIsKnown(const uint8_t *uuid) { return !memcmp(uuid, windowManagerUUID, 16); }

// The first instructions of the two SkyLight functions the loader writes into: `SLSTransactionSetGlobalVisibleWindowList` and
// `SLSTransactionSetMenuBarSystemOverrideAlpha`.
static const uint32_t visibleListStart[2] = {0xd503237f, 0xa9be4ff4};
static const uint32_t menuBarStart[3] = {0xd503237f, 0x6dbd23e9, 0xa9014ff4};

/// Whether two functions start as those two do.
static inline BOOL SkyLightStartsAreKnown(const void *visibleList, const void *menuBar) {
    return !memcmp(visibleList, visibleListStart, sizeof(visibleListStart)) && !memcmp(menuBar, menuBarStart, sizeof(menuBarStart));
}
