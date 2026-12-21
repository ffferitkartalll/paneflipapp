#import <Foundation/Foundation.h>
#import <mach-o/loader.h>
#import <string.h>
#import "DockImage.h"

/// The Dock builds this payload was made for: the DockBar, the object that holds the tiles, is a global of the Dock at `bar` (before the image's slide), found with
/// Ghidra on a copy of the Dock; `globals` is the Dock's `DockCore` object whose `darkDock` the floor's separator is dressed by; `outsideDrag` is where the Dock's dragging code returns from turning off the place it opens for a dragged icon left of Finder or right of the Trash. Another Dock has other addresses, so it is left alone.
typedef struct { uint8_t uuid[16]; uintptr_t bar; uintptr_t globals; uintptr_t writeGate; uintptr_t outsideDrag; } KnownDock;
static const KnownDock knownDocks[] = {
    {{0xC5, 0x39, 0x75, 0xB1, 0x29, 0x56, 0x3E, 0xD4, 0xB6, 0x99, 0xD4, 0xCE, 0x2E, 0x6A, 0x60, 0x2C}, 0x100329ba8, 0x100329c20, 0x100329c32},
    {{0xD0, 0x63, 0x1A, 0x88, 0x21, 0x75, 0x37, 0x1A, 0xA9, 0x4A, 0xE7, 0x10, 0xE2, 0x8C, 0x5F, 0xA0}, 0x10033b048, 0x10033b0c0, 0x10033b0d2, 0x100077b14}, // macOS 26C62
};

/// Whether this Dock is one of the builds above (its image's UUID): the payload leaves any other alone, and so does what hides the Dock for it (`PaneFlipDockPreload`).
static inline BOOL DockIsKnown(void) {
    const struct mach_header_64 *header = (const struct mach_header_64 *)DockHeader();
    const struct load_command *command = (const struct load_command *)(header + 1);
    for (uint32_t i = 0; header && i < header->ncmds; i++, command = (const struct load_command *)((const char *)command + command->cmdsize)) {
        if (command->cmd != LC_UUID) continue;
        for (size_t k = 0; k < sizeof(knownDocks) / sizeof(*knownDocks); k++)
            if (!memcmp(((const struct uuid_command *)command)->uuid, knownDocks[k].uuid, 16)) return YES;
    }
    return NO;
}
