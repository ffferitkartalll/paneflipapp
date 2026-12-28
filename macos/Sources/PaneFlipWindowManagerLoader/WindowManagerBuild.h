#include <stdint.h>

/// An instruction the loader looks at or replaces, or the start of a function it takes over: where it is, and the words that must stand there.
typedef struct { uint32_t at, words[4]; } WindowManagerSite;

/// Which of the entries written for one build the loader takes: the registers and the stack around some of the sites are not the same in every build.
enum { codes27_3, codes27_2, codes27_0 };

/// One WindowManager (the arm64e slice, by its LC_UUID): every address the loader works with, from the image's start. What each one is stands where the
/// loader uses it.
typedef struct {
    uint8_t uuid[16];
    uint32_t codes, padding;   // padding: zeros at the end of the code, from 0x30 before to 0x100 after it
    uint32_t frameFunction, revealHelper, displaysFunction, displaysValues, displaysSort, displaysRelease, labelsUnion, colorCreate, cardHandler,
             orderFunction, packFunction, groupFunction, groupPackFunction, windowKeyFunction, appFindFunction;
    uint32_t revealType;   // only where the function has no helper: the global that points to the type of its state
    uint32_t spaceSkipped, alphaSkipped, gesturePage;
    WindowManagerSite revealFunction, spaceTest, alphaTest, gestureHandler;   // the words from the address on
    // The words from the one before the address to the one after it.
    WindowManagerSite labelsCall, colorLoad, cardCapture, cardRoute, cardMaker, cardDraw, animatorStep, packCall, groupCall, groupPackCall, itemKeyLoad,
                      itemNumberLoad, appKeyLoad, viewKeyLoad, windowKeyCall, iconFindCall, nameFindCall;
} WindowManagerBuild;

static const WindowManagerBuild windowManagerBuilds[] = {
    {   // macOS 27.3 and 27.3.1
        .uuid = {0x4E, 0x9F, 0xE2, 0x32, 0xB2, 0xEF, 0x3D, 0x5E, 0x8E, 0x41, 0x10, 0x26, 0xE6, 0x5C, 0x26, 0x8B},
        .codes = codes27_3, .padding = 0x59ff00,
        .frameFunction = 0x229448, .revealHelper = 0x3b2b4, .displaysFunction = 0x396b58, .displaysValues = 0x103994,
        .displaysSort = 0x2724f4, .displaysRelease = 0x4a168c, .labelsUnion = 0x49f43c, .colorCreate = 0x49ed6c,
        .cardHandler = 0x179ad0, .orderFunction = 0x18658, .packFunction = 0x16054, .groupFunction = 0x22b178,
        .groupPackFunction = 0x168d8, .windowKeyFunction = 0x6349c, .appFindFunction = 0x451f8,
        .revealFunction = {0x2394f4, {0xd503237f, 0xaa1e03e1, 0x97f8076e, 0xaa0103fe}},
        .spaceTest = {0x3a7e5c, {0xf87b7ad7, 0xaa1703e0, 0x97f2df6e, 0x360061e1}},
        .alphaTest = {0x1b12d0, {0xb9805b48, 0x8b080328, 0x39402109, 0x7100053f}},
        .spaceSkipped = 0x3a8aa4, .alphaSkipped = 0x1b1300, .gesturePage = 0x1dd000,
        .gestureHandler = {0x3dba24, {0xd0fff010, 0x912ef210, 0xd28d5611}},
        .labelsCall = {0x175d0, {0x6d411f06, 0x94121f9b, 0xad4307e4}},
        .colorLoad = {0xfd724, {0xf0002928, 0xf9442502, 0xaa1803e0}},
        .cardCapture = {0x1773a0, {0xaa1303fa, 0xa9015819, 0x39008015}},
        .cardRoute = {0x1763ec, {0xb4000396, 0xf9401eb7, 0xd2800000}},
        .cardMaker = {0xb3a18, {0xd73f0931, 0xf9406a60, 0xa90d5a74}},
        .cardDraw = {0x174dd4, {0xaa1303e1, 0x940cad92, 0xa9497bfd}},
        .animatorStep = {0x15a7e4, {0xd65f0fff, 0x1e613808, 0x90002588}},
        .packCall = {0x229798, {0x4eab1d67, 0x97f7b22f, 0xaa1403e0}},
        .groupCall = {0x22d6b8, {0xaa1403e0, 0x97fff6b0, 0xaa0003f3}},
        .groupPackCall = {0x22bb74, {0x4ea31c67, 0x97f7ab59, 0xaa1703e0}},
        .itemKeyLoad = {0x22d05c, {0xfd005be0, 0xfd400900, 0xfd003fe0}},
        .itemNumberLoad = {0x22d670, {0x9400010d, 0xfd4063e0, 0x6d00814f}},
        .appKeyLoad = {0x1d8ad4, {0xb40001c8, 0x29426116, 0xf9400aa8}},
        .viewKeyLoad = {0x3aed14, {0xfd400908, 0xf9400915, 0xf90033e0}},
        .windowKeyCall = {0x2318f4, {0xf94093e1, 0x97f8c6ea, 0xaa178297}},
        .iconFindCall = {0x13840c, {0xaa1503e0, 0x97fc337b, 0x360002e1}},
        .nameFindCall = {0x2323f4, {0xaa1b03e0, 0x97f84b81, 0x360001e1}},
    },
    {   // macOS 27.2 and 27.2.1
        .uuid = {0xDA, 0x71, 0x53, 0x08, 0xD7, 0x0A, 0x37, 0xC0, 0xB0, 0x20, 0x14, 0x31, 0xA9, 0x9E, 0x41, 0xA1},
        .codes = codes27_2, .padding = 0x593f00,
        .frameFunction = 0x2223d4, .revealHelper = 0x3b2e4, .displaysFunction = 0x38d278, .displaysValues = 0x100680,
        .displaysSort = 0x26afb0, .displaysRelease = 0x496774, .labelsUnion = 0x494514, .colorCreate = 0x493e44,
        .cardHandler = 0x174258, .orderFunction = 0x18688, .packFunction = 0x16084, .groupFunction = 0x224104,
        .groupPackFunction = 0x16908, .windowKeyFunction = 0x630a8, .appFindFunction = 0x45144,
        .revealFunction = {0x232628, {0xd503237f, 0xaa1e03e1, 0x97f8232d, 0xaa0103fe}},
        .spaceTest = {0x39e740, {0xf87b7ad7, 0xaa1703e0, 0x97f30446, 0x36006221}},
        .alphaTest = {0x1a9608, {0xb9805b48, 0x8b080328, 0x39402109, 0x7100053f}},
        .spaceSkipped = 0x39f390, .alphaSkipped = 0x1a9638, .gesturePage = 0x1d7000,
        .gestureHandler = {0x3d23fc, {0xb0fff030, 0x91061210, 0xd28d5611}},
        .labelsCall = {0x17600, {0x6d411f06, 0x9411f3c5, 0xad4307e4}},
        .colorLoad = {0xfa538, {0xd00028e8, 0xf9442d02, 0xaa1803e0}},
        .cardCapture = {0x171b28, {0xaa1303fa, 0xa9015819, 0x39008015}},
        .cardRoute = {0x170b74, {0xb4000396, 0xf9401eb7, 0xd2800000}},
        .cardMaker = {0xb1754, {0xd73f0931, 0xf9406a60, 0xa90d5a74}},
        .cardDraw = {0x16f55c, {0xaa1303e1, 0x940c97ea, 0xa9497bfd}},
        .animatorStep = {0x156630, {0xd65f0fff, 0x1e613808, 0x90002548}},
        .packCall = {0x222724, {0x4eab1d67, 0x97f7ce58, 0xaa1403e0}},
        .groupCall = {0x2268dc, {0xaa1403e0, 0x97fff60a, 0xaa0003f3}},
        .groupPackCall = {0x224f5c, {0x4eac1d87, 0x97f7c66b, 0xaa1403e0}},
        .itemKeyLoad = {0x226280, {0xfd005be0, 0xfd400900, 0xfd003fe0}},
        .itemNumberLoad = {0x226894, {0x9400010d, 0xfd4063e0, 0x6d00814f}},
        .appKeyLoad = {0x1d209c, {0xb40001c8, 0x29426116, 0xf9400aa8}},
        .viewKeyLoad = {0x3a566c, {0xfd400908, 0xf9400915, 0xf90033e0}},
        .windowKeyCall = {0x22ab18, {0xf94093e1, 0x97f8e164, 0xaa178297}},
        .iconFindCall = {0x1348b0, {0xaa1503e0, 0x97fc4225, 0x360002e1}},
        .nameFindCall = {0x22b60c, {0xaa1b03e0, 0x97f866ce, 0x360001e1}},
    },
    {   // macOS 27.0 and 27.0.1
        .uuid = {0x86, 0x37, 0xE3, 0x49, 0xF5, 0xCB, 0x35, 0x66, 0x83, 0x10, 0x75, 0x52, 0xD8, 0x5F, 0x69, 0x07},
        .codes = codes27_0, .padding = 0x53bf00,
        .frameFunction = 0x1feaf4, .displaysFunction = 0x353234, .displaysValues = 0xf9880,
        .displaysSort = 0x3532e8, .displaysRelease = 0x44cfbc, .labelsUnion = 0x44ad6c, .colorCreate = 0x44a6bc,
        .cardHandler = 0x165a5c, .orderFunction = 0x17f5c, .packFunction = 0x1597c, .groupFunction = 0x200808,
        .groupPackFunction = 0x16200, .windowKeyFunction = 0x61318, .appFindFunction = 0x44668,
        .revealType = 0x5a99c8,
        .revealFunction = {0x20e31c, {0xd503237f, 0xa9ba6ffc, 0xa90167fa, 0xa9025ff8}},
        .spaceTest = {0x363650, {0xf8797ab7, 0xaa1703e0, 0x97f3e9af, 0x36005901}},
        .alphaTest = {0x193c9c, {0xb9805748, 0x8b080328, 0x39402109, 0x7100053f}},
        .spaceSkipped = 0x36417c, .alphaSkipped = 0x193ccc, .gesturePage = 0x1bc000,
        .gestureHandler = {0x3913c8, {0xf0fff150, 0x9114d210, 0xd2994091}},
        .labelsCall = {0x16ef8, {0x6d411f06, 0x9410cf9d, 0xad4307e4}},
        .colorLoad = {0xf389c, {0xf0002648, 0xf9408d02, 0xaa1803e0}},
        .cardCapture = {0x1620e8, {0xaa1303fa, 0xa9015819, 0x39008015}},
        .cardRoute = {0x16114c, {0xb4000396, 0xf9401eb7, 0xd2800000}},
        .cardMaker = {0xadd5c, {0xd73f0931, 0xf9405a60, 0xa90b5a74}},
        .cardDraw = {0x15fc58, {0xaa1303e1, 0x940bb041, 0xa9497bfd}},
        .animatorStep = {0x14e29c, {0xd65f0fff, 0x1e613808, 0xf00022a8}},
        .packCall = {0x1fee30, {0x4ea91d27, 0x97f85ad3, 0xaa1403e0}},
        .groupCall = {0x2029ac, {0xaa1403e0, 0x97fff797, 0xaa0003f3}},
        .groupPackCall = {0x201660, {0x4eac1d87, 0x97f852e8, 0xaa1403e0}},
        .itemKeyLoad = {0x2028c8, {0xad0183e1, 0xfd40096c, 0xf9400956}},
        .itemNumberLoad = {0x202970, {0x94000121, 0x94000104, 0xeb5c077f}},
        .appKeyLoad = {0x1b6940, {0xb4000588, 0x29425d1c, 0xaa17839a}},
        .viewKeyLoad = {0x36a92c, {0xfd400908, 0xf9400914, 0xaa1a03e0}},
        .windowKeyCall = {0x206d1c, {0xf94023e1, 0x97f9697f, 0xaa178288}},
        .iconFindCall = {0x12cfd4, {0xaa1503e0, 0x97fc5da5, 0x360002e1}},
        .nameFindCall = {0x207400, {0xaa1303e0, 0x97f8f49a, 0x360001c1}},
    },
};
