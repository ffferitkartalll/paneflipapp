// The code `PaneFlipWindowManagerLoader` copies into WindowManager for the layout's Mission Control (see `ZoneLayoutCode.c`), and the part of the
// area page it works with. The Dock payload writes the zones and the windows (`ZoneArea`), the loader the three addresses.
#include <stdint.h>

enum { zoneLimit = 64, windowLimit = 128, taggedLimit = 128, leftOutLimit = 16 };

typedef struct {
    uint32_t on;                                    // +0
    char unused[0x1100 - 4];
    uint32_t leftOutCount, leftOut[leftOutLimit];    // +0x1100: the displays Mission Control is not to know of (the payload)
    char unused1[0x2000 - 0x1104 - leftOutLimit * 4];
    uint32_t zoneCount, unused2;                    // +0x2000
    double zones[zoneLimit][4];                     // +0x2008: x, y, width, height
    uint32_t matched, windowCount;                  // +0x2808
    struct { float x, y, w, h; uint32_t zone; } windows[windowLimit];   // +0x2810: where each window stands, and its zone
    uint32_t unused3;
    uint64_t packWindows, packGroups, groupLayout;  // +0x3218: the system's functions
    uint32_t keyCount, unused4;                     // +0x3230
    struct { uint64_t used; uint32_t zone, unused; } keys[windowLimit];   // +0x3238: the group keys of the layout being made
    uint64_t windowKey, appFind;                    // +0x3a38: the system's functions of the tagged calls (the loader)
    uint32_t taggedCount, unused5;                  // +0x3a48
    struct { uint32_t window, tag; } tagged[taggedLimit];   // +0x3a50: the listed windows, each with its zone's number plus one (the payload)
} ZoneLayoutPage;
_Static_assert(__builtin_offsetof(ZoneLayoutPage, windows) == 0x2810 && __builtin_offsetof(ZoneLayoutPage, packWindows) == 0x3218, "the payload's ZoneArea");
_Static_assert(__builtin_offsetof(ZoneLayoutPage, windowKey) == 0x3a38 && __builtin_offsetof(ZoneLayoutPage, taggedCount) == 0x3a48, "the code's assembly");
_Static_assert(sizeof(ZoneLayoutPage) <= 0x4000, "one page");

// The page after the area page: the cards of the layout's Mission Control as WindowManager last drew them, and the ones the app scrolls.
enum { cardLimit = 80 };   // shortcut: cards, icons, names and outlines past this many stay put in a scroll; raise it (one page) if seen
// A command of the app, in a posted event's source user data: this mark in the top 16 bits, one of these in the next 16, the value in the low 32.
enum { cardCommandMark = 0x5046, cardTake = 1, cardMove = 2, cardLand = 3, cardDrop = 4, cardTakeFrame = 5,
       cardFrom = 6, cardTo = 7 };   // the display that moves, its two corners: x in the upper 16 bits, y in the lower
typedef struct {
    uint32_t window, state, calls, stamp;   // state: 0 WindowManager's, 1 the app's, 2 a layout is on its way, 3 and WindowManager has drawn it as laid out; stamp: when last drawn
    double from;                             // the matrix's x translation when it was taken; a frame's: the `model` it was last drawn under
    double matrix[16];                       // what is drawn: points of the screen to points of the window
    double scale, x, y;                      // what WindowManager drew last: the matrix's diagonal and translation
    uint64_t frame;                          // the system's frame round a card: drawn where WindowManager puts it, moved by what its layout is ahead
} ZoneCard;
typedef struct {
    uint64_t set, create, commit, release, connection, field;   // the system's functions (the loader)
    uint32_t draws, landed;                                      // landed: the next layout is the one a scroll ends with
    uint32_t instant;                                            // instant: the next frame of WindowManager's animator finishes it
    int32_t moved, landing, model;                               // in sixteenths of a point from where the cards were taken: drawn, going to, laid out
    uint32_t moving, from, to;                                   // a scroll is on its way, and the corners of its display
    int32_t laid;                                                // `model` once the animator's frame is done
    int32_t zones[zoneLimit][4];                                 // the zones of the last layout, in sixteenths of a point
    uint32_t zoneCount;
    uint32_t numbered, number[windowLimit];                      // the window numbers of the single windows' items, in their order (the loader's `zoneNumberItem`)
    ZoneCard cards[cardLimit];
} ZoneCardPage;
_Static_assert(sizeof(ZoneCardPage) <= 0x4000, "one page");
_Static_assert(__builtin_offsetof(ZoneCardPage, numbered) == 0x45c, "the code's assembly");
void *zoneLeaveOutDisplays(void *);                          // in the display list's code
void zoneCardTransform(void *, uint32_t, const double *);   // in place of the call that draws a card
void zoneCardCommand(void *event);
void zoneNumberItem(void);                                   // in place of the load that follows an item's making with grouping off
void zoneAnimatorStep(void);                                 // in place of the animator's frame time
void zoneRouteEntry(void);                                   // in front of the cards' event route

typedef struct { void *frames, *groups; } Layout;
Layout zoneGroupLayout(char *, double, double, double, double, double, double);
// The three entries the loader points the system's calls at.
void zoneGroupsEntry(void), zoneWindowsEntry(void);
// And the five that give a second zone's windows the application's icon and name (their registers are the calling instructions').
void zoneTagItemKey(void), zoneTagAppKey(void), zoneTagViewKey(void), zoneTagWindowKey(void), zoneUntagIcon(void), zoneUntagName(void);
