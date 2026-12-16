#import <objc/runtime.h>
#include <stdint.h>

/// The Dock makes Finder's tile (`DOCKDesktopTile`) one that cannot be dragged, by clearing its `_canBeDragged` bit; this sets or clears that bit. The bit's place in its byte is the known Dock build's.
static inline void DockFinderDrag(id tile, BOOL on) {
    Ivar ivar = class_getInstanceVariable(object_getClass(tile), "_canBeDragged");
    if (!ivar || ivar_getOffset(ivar) != 8) return;
    uint8_t *byte = (uint8_t *)(__bridge void *)tile + 8;
    *byte = on ? *byte | 0x40 : *byte & ~0x40;
}
