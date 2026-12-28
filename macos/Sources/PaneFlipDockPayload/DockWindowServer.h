#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>

/// The window server's private functions the Mission Control of macOS 26 is changed with, looked up once by name.
typedef struct {
    int (*connection)(void);
    CGError (*setAlpha)(int, uint32_t, float);
    CGError (*owner)(int, uint32_t, int *);
    CGError (*bounds)(int, uint32_t, CGRect *);
    CFTypeRef (*begin)(int);
    CGError (*setSystemAlpha)(CFTypeRef, uint32_t, float);
    CGError (*setLockedBounds)(CFTypeRef, uint32_t, CGRect);
    CGError (*commit)(CFTypeRef, int);
} DockWindowServer;

static inline const DockWindowServer *WindowServer(void) {
    static DockWindowServer server;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        server.connection = dlsym(RTLD_DEFAULT, "SLSMainConnectionID");
        server.setAlpha = dlsym(RTLD_DEFAULT, "SLSSetWindowAlpha");
        server.owner = dlsym(RTLD_DEFAULT, "SLSGetWindowOwner");
        server.bounds = dlsym(RTLD_DEFAULT, "SLSGetWindowBounds");
        server.begin = dlsym(RTLD_DEFAULT, "SLSTransactionCreate");
        server.setSystemAlpha = dlsym(RTLD_DEFAULT, "SLSTransactionSetWindowSystemAlpha");
        server.setLockedBounds = dlsym(RTLD_DEFAULT, "SLSTransactionSetWindowLockedBounds");
        server.commit = dlsym(RTLD_DEFAULT, "SLSTransactionCommit");
    });
    return &server;
}
