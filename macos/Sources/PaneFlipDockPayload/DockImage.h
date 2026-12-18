#import <mach-o/dyld.h>

/// The Dock's own image. Not image 0: a library inserted at launch (`PaneFlipDockPreload`) stands before it.
static inline uint32_t DockImage(void) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++)
        if (_dyld_get_image_header(i)->filetype == MH_EXECUTE) return i;
    return 0;
}
static inline const struct mach_header *DockHeader(void) { return _dyld_get_image_header(DockImage()); }
static inline intptr_t DockSlide(void) { return _dyld_get_image_vmaddr_slide(DockImage()); }
