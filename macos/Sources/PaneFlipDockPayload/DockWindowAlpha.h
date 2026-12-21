// The window server's call that sets a window's alpha, found at run time (shared by the preload's veil and the payload's slide away).
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>

typedef CGError (*DockSetAlpha)(int connection, uint32_t window, float alpha);

/// Gives the connection and the call; NO when this system does not have them (then nothing is hidden).
static inline BOOL DockWindowAlpha(int *connection, DockSetAlpha *setAlpha) {
    static int (*mainConnection)(void);
    static DockSetAlpha set;
    if (!set) {
        void *skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW);
        mainConnection = skyLight ? dlsym(skyLight, "SLSMainConnectionID") : NULL;
        set = skyLight ? dlsym(skyLight, "SLSSetWindowAlpha") : NULL;
        if (!mainConnection || !set) { mainConnection = NULL; set = NULL; return NO; }
    }
    *connection = mainConnection();
    *setAlpha = set;
    return YES;
}
