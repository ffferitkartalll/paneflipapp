// Puts the zone area into WindowManager, the system process that draws Mission Control: its function that gives the frame Mission Control lays
// windows out in is sent through a few instructions that give the frame of a zone instead, while a shared page says so. The page is mapped into the
// Dock too, where the payload writes it. It is arm64e and needs the debugger entitlement (and the system's protection off), as the Dock loader does.
// It also leaves the other displays out (see `spaceCode`, `displaysCode` and `alphaCode`), lets a zone's windows take its room (see `labelsCode`), lights the card under the pointer in the app's colour (see `colorCode`), keeps the other windows out of Mission Control (see `keepCode`), its row of desktops closed (see `revealCode`) and the menu bar in sight (see `menuBarCode`), lets the system's gesture open the zone's Mission Control only (see `gestureCode`), lights a card for the app's arrow keys (see `cardCaptureCode`), and lays every zone's windows out inside it at once (see `ZoneLayoutCode.c`).
// Everything is written with WindowManager stopped, once no thread stands inside bytes to be overwritten; it goes on by itself if this tool dies.
// It takes no arguments. Exit codes: 0 done (the Dock's addresses of the pages are in `area`), 1 failed, 3 an unknown WindowManager. Another binary
// (LC_UUID), shared cache or SkyLight function gives 3 before anything is written; a 1, or a 3 for a site that does not match, can leave what was written before it.
#include <Foundation/Foundation.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <mach-o/dyld_images.h>
#include <mach-o/loader.h>
#include <libproc.h>
#include <notify.h>
#include <stdio.h>
#include <string.h>
#include <dlfcn.h>
#include <ptrauth.h>
#include <objc/runtime.h>
#include "ZoneLayoutCode.h"

#if !defined(__arm64__) || !__has_feature(ptrauth_calls)
#error "Build the WindowManager loader with -arch arm64e, not arm64"
#endif

enum { PAGE = 0x4000 };

// The arm64e slice of WindowManager of macOS 26C62: every offset below is of this binary.
static const uint8_t windowManagerUUID[16] = {0x4E, 0x9F, 0xE2, 0x32, 0xB2, 0xEF, 0x3D, 0x5E, 0x8E, 0x41, 0x10, 0x26, 0xE6, 0x5C, 0x26, 0x8B};

// The function (WindowManager of macOS 26C62, arm64e) is pure: the frame of a display and the Dock's inset in, the frame to lay out in out. It is
// found by its offset from the image's start and its first instructions.
static const mach_vm_address_t frameFunction = 0x229448;
static const uint32_t frameFunctionStart[8] = {
    0xd503237f, 0x6dbe23e9, 0xa9017bfd, 0x910043fd, 0x4ea61cc8, 0x364001a0, 0x12003c08, 0x72001d08,
};

// Runs in place of the function. The shared page (one page after the code) holds: +0 on (u32), +8 the zone's x, y, width, height (doubles, top-left
// origin). While on, a display frame that holds the zone's centre gives the zone's frame; otherwise the function's first four instructions run here and
// it goes on after them. Keep the words and the offset of the last literal in step.
static uint32_t code[] = {
    0x1002000b, // adr x11, #16384
    0xb940016c, // ldr w12, [x11]
    0x340002ac, // cbz w12, 0x5c
    0x6d40c570, // ldp d16, d17, [x11, #0x8]
    0x6d41cd72, // ldp d18, d19, [x11, #0x18]
    0x1e6c1014, // fmov d20, #0.50000000
    0x1f544255, // fmadd d21, d18, d20, d16
    0x1f544676, // fmadd d22, d19, d20, d17
    0x1e6022a0, // fcmp d21, d0
    0x540001cb, // b.lt 0x5c
    0x1e6122c0, // fcmp d22, d1
    0x5400018b, // b.lt 0x5c
    0x1e622817, // fadd d23, d0, d2
    0x1e7722a0, // fcmp d21, d23
    0x5400012a, // b.ge 0x5c
    0x1e632837, // fadd d23, d1, d3
    0x1e7722c0, // fcmp d22, d23
    0x540000ca, // b.ge 0x5c
    0x1e604200, // fmov d0, d16
    0x1e604221, // fmov d1, d17
    0x1e604242, // fmov d2, d18
    0x1e604263, // fmov d3, d19
    0xd65f03c0, // ret 
    0xd503237f, // pacibsp 
    0x6dbe23e9, // stp d9, d8, [sp, #-0x20]!
    0xa9017bfd, // stp x29, x30, [sp, #0x10]
    0x910043fd, // add x29, sp, #0x10
    0x58000070, // ldr x16, #0xc
    0xd61f0200, // br x16
    0xd503201f, // nop 
    0x00000000, // (the address to go on at, written by the loader)
    0x00000000, // (the address to go on at, written by the loader)
};
static const size_t resumeOffset = 0x78;

// Keeps the row of desktops at the top of Mission Control closed while the area is on: WindowManager's update of Mission Control gets "not revealed"
// in the byte its state keeps for that row (the pointer at the top edge sets it). The code stands 0x180 after the area code and reads the area page's
// "on"; the function's first instructions call a helper, which is called here by its address. After an update the byte's offset is measured in the
// running function: x27 - x19 where it reads the struct (0x239960 here), and byte 0 there is 1 with the pointer at the top edge.
static const mach_vm_address_t revealFunction = 0x2394f4, revealHelper = 0x3b2b4;
static const uint32_t revealFunctionStart[4] = {0xd503237f, 0xaa1e03e1, 0x97f8076e, 0xaa0103fe};
static uint32_t revealCode[] = {
    0x1001f410, // adr x16, #0x3e80 (the area page)
    0xb9400211, // ldr w17, [x16]
    0x34000051, // cbz w17, #8
    0x390e601f, // strb wzr, [x0, #0x398]
    0xd503237f, // pacibsp
    0xaa1e03e1, // mov x1, x30
    0x580000d0, // ldr x16, #0x18
    0xd63f0200, // blr x16
    0xaa0103fe, // mov x30, x1
    0x580000b0, // ldr x16, #0x14
    0xd61f0200, // br x16
    0xd503201f, // nop
    0x00000000, 0x00000000, // (the helper, written by the loader)
    0x00000000, 0x00000000, // (the address to go on at, written by the loader)
};
static const size_t revealOffset = 0x180, revealHelperAt = 0x30, revealResume = 0x38;

// Leaves displays' desktops out of Mission Control: WindowManager builds it for each desktop on the screens, one at a time; while the area is on, a
// desktop the page lists (+0x1180: u64 each, 0 ends: those of the displays left out) is passed over as one it does not know, so nothing is made or
// sent for it (a full screen app's would be drawn as Mission Control otherwise). The test it passes them with (`tbz w1`) jumps to a short jump in
// the zero padding at the end of WindowManager's code, which reaches the code 0x400 after the area code. Only x16 and x17 are used.
static const mach_vm_address_t spaceTest = 0x3a7e5c, spacePadding = 0x59ff00, spaceMatched = 0x3a7e6c, spaceSkipped = 0x3a8aa4;
static const uint32_t spaceTestWords[4] = {0xf87b7ad7, 0xaa1703e0, 0x97f2df6e, 0x360061e1};   // ldr x23 (the desktop); mov; bl (look it up); tbz w1
static uint32_t spaceCode[] = {
    0x360001a1, // tbz w1, #0, 0x34 (not known: passed over)
    0x1001dff0, // adr x16, #0x3bfc (the area page)
    0xb9400211, // ldr w17, [x16] (on)
    0x34000111, // cbz w17, 0x2c
    0x91400610, 0x91060210, // add x16, x16, #0x1180 (the list)
    0xf8408611, // loop: ldr x17, [x16], #8
    0xb4000091, // cbz x17, 0x2c (the list's end)
    0xeb1102ff, // cmp x23, x17
    0x54000080, // b.eq 0x34 (listed: passed over)
    0x17fffffc, // b loop
    0x580000b0, // ldr x16, #0x14
    0xd61f0200, // br x16
    0x580000b0, // ldr x16, #0x14
    0xd61f0200, // br x16
    0xd503201f, // nop
    0x00000000, 0x00000000, // (where a known desktop goes on, written by the loader)
    0x00000000, 0x00000000, // (where a desktop passed over goes on, written by the loader)
};
static const size_t spaceOffset = 0x400, spaceMatchedAt = 0x40, spaceSkippedAt = 0x48;

// Leaves displays out of Mission Control's state: the function that gives WindowManager its displays (their values, sorted) runs here in full, and
// its list goes through `zoneLeaveOutDisplays` (`ZoneLayoutCode.c`), which takes out the displays the area page names (every display but the zone's;
// for a layout those showing a full screen app), so WindowManager neither switches, hides nor moves anything of those. It stands 0x240 after the
// area code.
static const mach_vm_address_t displaysFunction = 0x396b58, displaysValues = 0x103994, displaysSort = 0x2724f4, displaysRelease = 0x4a168c;
static const uint32_t displaysFunctionStart[4] = {0xd503237f, 0xf81e0ff3, 0xa9017bfd, 0x910043fd};
// shortcut: a display left out of the list is not released (a few bytes each time the zone's Mission Control opens); release it if that grows.
static uint32_t displaysCode[] = {
    0xd100c3ff, 0xa9027bfd, 0xf9000bf3, 0x910083fd, // sub sp; stp x29, x30; str x19; add x29
    0xaa1503f3, 0x580002b0, 0xd63f0200, 0xf90007e0, // mov x19, x21; ldr x16 (values); blr x16; str x0, [sp, #8]
    0x910023e0, 0xaa1303f5, 0x58000250, 0xd63f0200, // add x0, sp, #8; mov x21, x19; ldr x16 (sort); blr x16
    0xaa1503f3, 0xf94007e0, 0xb4000075, 0x580001f0, // mov x19, x21; ldr x0, [sp, #8]; cbz x21 (no error); ldr x16 (release)
    0xd63f0200, 0xaa1303f5, 0xb5000075, 0x580001b0, // blr x16; mov x21, x19; cbnz x21 (error: done); ldr x16 (the filter)
    0xd63f0200, 0xf9400bf3, 0xa9427bfd, 0x9100c3ff, // blr x16; done: ldr x19; ldp x29, x30; add sp
    0xd65f03c0, 0xd503201f,                         // ret; nop
    0x00000000, 0x00000000, // (values, written by the loader)
    0x00000000, 0x00000000, // (sort, written by the loader)
    0x00000000, 0x00000000, // (release, written by the loader)
    0x00000000, 0x00000000, // (the filter, written by the loader)
};
static const size_t zonesOffset = 0x1000;
extern const uint8_t zonesStart[] __asm("section$start$__TEXT$__zones"), zonesEnd[] __asm("section$end$__TEXT$__zones");
static const size_t displaysOffset = 0x240, displaysValuesAt = 0x68;

// Leaves the windows of the other displays as they are: Mission Control makes the windows it does not lay out clear (their system alpha), a
// display it does not know of whole (its wallpaper too). While the area is on, a window the page lists (+0x100 count, u32; +0x104 the windows,
// u32 each: the payload's windows of the other displays) gets no alpha. The test before the call (has an alpha, `cmp w9, #1`) jumps to a short jump
// 0x10 into the padding, which reaches the code 0x380 after the area code; the window is in x24.
static const mach_vm_address_t alphaTest = 0x1b12d0, alphaSkipped = 0x1b1300;
static const uint32_t alphaTestWords[4] = {0xb9805b48, 0x8b080328, 0x39402109, 0x7100053f};   // ldrsw; add; ldrb w9 (has an alpha); cmp w9, #1
static uint32_t alphaCode[] = {
    0x1001e410, // adr x16, #0x3c80 (the area page)
    0xb9400211, // ldr w17, [x16] (on)
    0x34000131, // cbz w17, 0x2c
    0xb9410211, // ldr w17, [x16, #0x100] (count)
    0x91041210, // add x16, x16, #0x104
    0x340000d1, // loop: cbz w17, 0x2c
    0xb840460a, // ldr w10, [x16], #4
    0x6b18015f, // cmp w10, w24
    0x540000c0, // b.eq 0x38 (listed: no alpha)
    0x51000631, // sub w17, w17, #1
    0x17fffffb, // b loop
    0x7100053f, // cmp w9, #1 (as before)
    0x58000090, // ldr x16, #0x10
    0xd61f0200, // br x16
    0x58000090, // ldr x16, #0x10
    0xd61f0200, // br x16
    0x00000000, 0x00000000, // (where the test goes on, written by the loader)
    0x00000000, 0x00000000, // (after the call, written by the loader)
};
static const size_t alphaOffset = 0x380, alphaBackAt = 0x40, alphaSkippedAt = 0x48, alphaPadding = 0x10;

// Lets the windows of a zone take the room it has: Mission Control measures each window with its label, but the label's rect stands at (0, 0)
// while the window's stands where it is on the screens, so their union reaches from the display's corner and a zone far from it gets its windows
// small (over the whole display the union fits anyway). While the area is on the window's rect is kept alone: the call of `CGRectUnion` jumps to a
// short jump 0x20 into the padding, which reaches the code 0x600 after the area code.
static const mach_vm_address_t labelsCall = 0x175d0, labelsUnion = 0x49f43c, labelsPadding = 0x20;
static const uint32_t labelsWords[4] = {0x6d401704, 0x6d411f06, 0x94121f9b, 0xad4307e4};   // ldp; ldp; bl CGRectUnion; ldp (from 0x175c8, 0x175cc, the call, after it)
static uint32_t labelsCode[] = {
    0x1001d010, // adr x16, #0x3a00 (the area page)
    0xb9400211, // ldr w17, [x16] (on)
    0x34000051, // cbz w17, #8
    0xd65f03c0, // ret (the window's rect, as it is)
    0x58000050, // ldr x16, #8
    0xd61f0200, // br x16 (CGRectUnion)
    0x00000000, 0x00000000, // (CGRectUnion, written by the loader)
};
static const size_t labelsOffset = 0x600, labelsUnionAt = 0x18;

// Lights the card under the pointer in the app's colour while the area is on. The frame's layer takes its colour from a colour of WindowManager's
// own (blue) when it is made: the load of that colour (`ldr x2`) calls `colorCode` instead, which gives a colour made once from the area page (+0x38:
// red, green, blue, alpha, doubles, sRGB; +0x30: the colour made, kept by WindowManager, cleared by the payload when the colour changes).
// It is reached by a call to a short jump 0x30 into the padding; the code stands 0x640 after the area code.
static const mach_vm_address_t colorLoad = 0xfd724, colorCreate = 0x49ed6c, colorPadding = 0x30;
static const uint32_t colorWords[3] = {0xf0002928, 0xf9442502, 0xaa1803e0};     // adrp x8; ldr x2, [x8, #0x848] (the colour); mov x0, x24
static uint32_t colorCode[] = {
    0x1001ce10, // adr x16, #0x39c0 (the area page)
    0xb9400211, // ldr w17, [x16] (on)
    0x340001d1, // cbz w17, plain
    0xf9401a02, // ldr x2, [x16, #0x30] (the colour made)
    0xb5000162, // cbnz x2, done
    0xa9bf7bfd, // stp x29, x30, [sp, #-16]!
    0x910003fd, // mov x29, sp
    0x6d438600, // ldp d0, d1, [x16, #0x38]
    0x6d448e02, // ldp d2, d3, [x16, #0x48]
    0x58000131, // ldr x17, create
    0xd63f0220, // blr x17
    0x1001ccb0, // adr x16, #0x3994 (the area page)
    0xf9001a00, // str x0, [x16, #0x30]
    0xaa0003e2, // mov x2, x0
    0xa8c17bfd, // ldp x29, x30, [sp], #16
    0xd65f03c0, // done: ret
    0xf9442502, // plain: ldr x2, [x8, #0x848] (as before)
    0xd65f03c0, // ret
    0x00000000, 0x00000000, // create: (CGColorCreateSRGB, written by the loader)
};
static const size_t colorOffset = 0x640, colorCreateAt = 0x48;

// Lets the system's Mission Control gesture (turned on by the app at the HID level, while System Settings keeps it off) open only the zone's
// Mission Control. Every call of the gesture's update handler keeps its time at +0x60 of the area page. A call more than 100 ms after the one before
// begins a gesture: it goes through from its start when the area is on (+0x58 says so for the rest of the gesture); with the area off it asks the
// payload for the zone (`notify_post` of the name at +0x78, its address at +0x68, both written by the loader) and is dropped, as every call after
// it is until the payload turns the area on: the rest of the gesture then goes through (Mission Control opens from there). A gesture let through
// gets every call to its end while the area stays on, and the payload keeps it on until no call can come (see `gestureMayGoOn` in the payload), so
// WindowManager never waits for an end it did not get. The update handler (a thunk, `adrp x16` first) jumps to a short jump 0x40 into the padding,
// which reaches the code 0x6a0 after the area code. All of that only while +0x70 says zone only (the payload's word, for the three and four fingers
// method): else, as on a new page, every gesture goes through from its start. +0x70 is read at a gesture's start only, so a change of method never
// cuts a gesture short.
static const mach_vm_address_t gestureHandler = 0x3dba24, gesturePage = 0x1dd000, gesturePadding = 0x40;
static const uint32_t gestureWords[3] = {0xd0fff010, 0x912ef210, 0xd28d5611};   // adrp x16; add x16, x16, #0xbbc; mov x17, #0x6ab0
static uint32_t gestureCode[] = {
    0x1001cb10, // adr x16, #0x3960 (the area page)
    0xd53be051, // mrs x17, cntvct_el0
    0xf9403209, // ldr x9, [x16, #0x60] (the time of the call before)
    0xf9003211, // str x17, [x16, #0x60]
    0xd5033bbf, // dmb ish (the time is out before "on" is read: the payload turns the area off, then reads the time)
    0xcb090229, // sub x9, x17, x9
    0xd293e00a, // mov x10, #0x9f00
    0xf2a0048a, // movk x10, #0x24, lsl #16 (2,400,000 ticks of 24 MHz: 100 ms)
    0xeb0a013f, // cmp x9, x10
    0x540001c9, // b.ls same
    0xb9400209, // ldr w9, [x16] (a new gesture: through from its start while the area is on)
    0xb940720a, // ldr w10, [x16, #0x70] (zone only)
    0x7100015f, // cmp w10, #0
    0x1a9f1529, // csinc w9, w9, wzr, ne (not zone only: through)
    0xb9005a09, // str w9, [x16, #0x58]
    0x350001a9, // cbnz w9, pass
    0xf9403609, // ldr x9, [x16, #0x68] (else the payload is asked for the zone, and the call is dropped)
    0xb40001c9, // cbz x9, drop
    0xa9bf7be0, // stp x0, x30, [sp, #-0x10]!
    0x9101e200, // add x0, x16, #0x78
    0xd63f0120, // blr x9
    0xa8c17be0, // ldp x0, x30, [sp], #0x10
    0xd65f03c0, // ret
    0xb9405a09, // same: ldr w9, [x16, #0x58]
    0x35000089, // cbnz w9, pass
    0xb9400209, // ldr w9, [x16] (the area came on in the middle of the gesture: the rest of it goes through)
    0x340000a9, // cbz w9, drop
    0xb9005a09, // str w9, [x16, #0x58]
    0x58000090, // pass: ldr x16, #0x10 (the page the adrp gave)
    0x580000b1, // ldr x17, #0x14
    0xd61f0220, // br x17 (the handler, after its adrp)
    0xd65f03c0, // drop: ret
    0x00000000, 0x00000000, // (the page, written by the loader)
    0x00000000, 0x00000000, // (the handler after its adrp, written by the loader)
};
static const size_t gestureOffset = 0x6a0, gesturePageAt = 0x80, gestureResumeAt = 0x88, gesturePostAt = 0x68, gestureNameAt = 0x78;

// Lets the app put the system's frame on a card without the pointer (its arrow keys). The system lights a card for the mouse events of a monitor of its
// own, which an event posted to WindowManager does not reach.
// - `cardCaptureCode` keeps (+0xa0 to +0xb8 of the area page, retained, newest first) the contexts of the four newest monitors of the cards (the layout's Mission Control
//   has one per display, and one may be made twice), area on or not. Monitors are numbered
//   with the lowest number free, so the cards' one has no number of its own (3, 4, 5…): it is known by the code that makes it (`cardMaker`, three
//   frames up: that code starts the monitor, whose handler is the cards' hover). The one kept before the four is released;
// - `cardRouteCode` hands an event the app marked (its source user data: `cardMark` for the newest, one to three more for the ones before) to that monitor's handler instead of the one it came by. Only while the area is on.
// Both replace one instruction with a call and run it themselves; the codes stand 0x840 and 0x7c0 after the area code.
static const mach_vm_address_t cardCapture = 0x1773a0, cardCapturePadding = 0x50, cardRoute = 0x1763ec, cardRoutePadding = 0x60, cardHandler = 0x179ad0;
static const mach_vm_address_t cardMaker = 0xb3a18;   // where the cards' monitor is started from
static const uint32_t cardCaptureWords[3] = {0xaa1303fa, 0xa9015819, 0x39008015};   // mov x26, x19; stp x25, x22, [x0, #0x10] (the context); strb w21, [x0, #0x20]
static const uint32_t cardRouteWords[3] = {0xb4000396, 0xf9401eb7, 0xd2800000};     // cbz x22; ldr x23, [x21, #0x38] (the context); mov x0, #0
static const uint32_t cardMakerWords[2] = {0xd73f0931, 0xf9406a60};   // blraa x9, x17 (starts the monitor); ldr x0, [x19, #0xd0]
static uint32_t cardCaptureCode[] = {
    0xa9015819, // stp x25, x22, [x0, #0x10]
    0xf94003b1, // ldr x17, [x29]
    0xf9400231, // ldr x17, [x17]
    0xf9400631, // ldr x17, [x17, #0x8]
    0xdac143f1, // xpaci x17
    0x580002b0, // ldr x16, #0x54
    0xeb10023f, // cmp x17, x16
    0x54000241, // b.ne 0x64
    0xa9be7bfd, // stp x29, x30, [sp, #-0x20]!
    0x910003fd, // mov x29, sp
    0x58000251, // ldr x17, #0x48
    0xd63f0220, // blr x17
    0xf9000be0, // str x0, [sp, #0x10]
    0x1001bc70, // adr x16, #14220
    0xf9405e11, // ldr x17, [x16, #0xb8]
    0xa94aaa09, // ldp x9, x10, [x16, #0xa8]
    0xa90b2a09, // stp x9, x10, [x16, #0xb0]
    0xf9405209, // ldr x9, [x16, #0xa0]
    0xf9005609, // str x9, [x16, #0xa8]
    0xf9005200, // str x0, [x16, #0xa0]
    0xaa1103e0, // mov x0, x17
    0x58000131, // ldr x17, #0x24
    0xd63f0220, // blr x17
    0xf9400be0, // ldr x0, [sp, #0x10]
    0xa8c27bfd, // ldp x29, x30, [sp], #0x20
    0xd65f03c0, // ret
    0x00000000, 0x00000000, // maker: (written by the loader)
    0x00000000, 0x00000000, // retain: (written by the loader)
    0x00000000, 0x00000000, // release: (written by the loader)
};
static uint32_t cardRouteCode[] = {
    0xf9401eb7, // ldr x23, [x21, #0x38]
    0x1001c1f0, // adr x16, #14396
    0xb9400211, // ldr w17, [x16]
    0x34000291, // cbz w17, 0x5c
    0xa9bf7bfd, // stp x29, x30, [sp, #-0x10]!
    0x910003fd, // mov x29, sp
    0xaa1303e0, // mov x0, x19
    0x52800541, // mov w1, #0x2a
    0x58000211, // ldr x17, #0x40
    0xd63f0220, // blr x17
    0xa8c17bfd, // ldp x29, x30, [sp], #0x10
    0xd2896b30, // mov x16, #0x4b59
    0xf2aa08d0, // movk x16, #0x5046, lsl #16
    0xcb100010, // sub x16, x0, x16
    0xf1000e1f, // cmp x16, #0x3
    0x54000108, // b.hi 0x5c
    0x1001c511, // adr x17, #14496
    0xf8707a31, // ldr x17, [x17, x16, lsl #3]
    0xb40000b1, // cbz x17, 0x5c
    0xaa1103f7, // mov x23, x17
    0x580000d6, // ldr x22, #0x18
    0xd28913b1, // mov x17, #0x489d
    0xdac10236, // pacia x22, x17
    0xd65f03c0, // ret
    0x00000000, 0x00000000, // field: (written by the loader)
    0x00000000, 0x00000000, // handler: (written by the loader)
};
static const size_t cardCaptureOffset = 0x840, cardMakerAt = 0x68, cardRetainAt = 0x70, cardReleaseAt = 0x78, cardRouteOffset = 0x7c0, cardFieldAt = 0x60, cardHandlerAt = 0x68;

// Keeps windows out of Mission Control while they stay on the screens. Two functions are sent through the code below, while a second shared page
// (one page after the code's page) says so:
// - WindowManager's handler of a window ordered in (`-[WMSpaceWindowManager spaceWindowManager:didOrderWindow:orderOp:relativeToWindow:]`): a
//   window listed as out (bit 0) and ordered while "skip" is on is heard as ordered out, so it leaves its model and Mission Control never lays it
//   out; the order of the payload's marker window (+0x1080) is written to +0x1084, so the payload knows every order it made before it was heard;
// - SkyLight's `SLSTransactionSetGlobalVisibleWindowList` (WindowManager says with it which windows the screens show): while "keep" is on every
//   window listed with a nonzero entry is put back into every list, at its place front to back, so it stays where it is.
// The page: +0 skip (u32), +4 keep (u32), +8 count (u32), +16 the windows front to back (window id, kept: u32 each); +0x1000 the shared-cache
// addresses the code calls (objc_msgSend, NSNumber, selectors); +0x1080 the marker, +0x1084 the marker heard (u32 each). The code is assembled from
// the stubs and a C function that merges the list. It stands at `keepSlot` in its page, which the page's first two words jump to.
static const mach_vm_address_t orderFunction = 0x18658;
static const uint32_t orderFunctionStart[4] = {0xd503237f, 0xa9bc5ff8, 0xa90157f6, 0xa9024ff4};
static const uint32_t visibleListStart[2] = {0xd503237f, 0xa9be4ff4};
static uint32_t keepCode[] = {
    0x14000020, // b _stubB (not run: the list function reaches the stub through the page's first word, written by the loader)
    0x00000000, // adr x9 (the keeping page, written by the loader for the place the code stands at)
    0x9140052a, // add x10, x9, #0x1, lsl #12
    0xb940814b, // ldr w11, [x10, #0x80] (the payload's marker window)
    0x6b03017f, // cmp w11, w3
    0x54000041, // b.ne 0x1c
    0xb900854b, // str w11, [x10, #0x84] (heard: every order the payload made before it is heard too)
    0xb940012a, // ldr w10, [x9]
    0x340001aa, // cbz w10, 0x54
    0xb4000184, // cbz x4, 0x54
    0xb940092b, // ldr w11, [x9, #0x8]
    0x9100412c, // add x12, x9, #0x10
    0x3400012b, // cbz w11, 0x54
    0xb940018d, // ldr w13, [x12]
    0xb940058e, // ldr w14, [x12, #0x4]
    0x9100218c, // add x12, x12, #0x8
    0x5100056b, // sub w11, w11, #0x1
    0x6b0301bf, // cmp w13, w3
    0x54ffff41, // b.ne 0x30
    0x3600004e, // tbz w14, #0, 0x54 (only put back into the list: as it is)
    0xaa1f03e4, // mov x4, xzr (heard as an order out)
    0xd503237f, // pacibsp
    0xa9bc5ff8, // stp x24, x23, [sp, #-0x40]!
    0xa90157f6, // stp x22, x21, [sp, #0x10]
    0xa9024ff4, // stp x20, x19, [sp, #0x20]
    0x58000070, // ldr x16, #0xc
    0xd61f0200, // br x16
    0xd503201f, // nop
    0x00000000, // (an address to go on at, written by the loader)
    0x00000000, // (an address to go on at, written by the loader)
    0xd503201f, // nop
    0xd503201f, // nop
    0x00000000, // adr x9 (the keeping page, written by the loader for the place the code stands at)
    0xb940052a, // ldr w10, [x9, #0x4]
    0x3400016a, // cbz w10, 0xb4
    0xa9be07e0, // stp x0, x1, [sp, #-0x20]!
    0xf9000bfe, // str x30, [sp, #0x10]
    0xaa0103e0, // mov x0, x1
    0xaa0903e1, // mov x1, x9
    0x91400522, // add x2, x9, #0x1, lsl #12
    0x9400000c, // bl _merge
    0xaa0003e1, // mov x1, x0
    0xf94003e0, // ldr x0, [sp]
    0xf9400bfe, // ldr x30, [sp, #0x10]
    0x910083ff, // add sp, sp, #0x20
    0xd503237f, // pacibsp
    0xa9be4ff4, // stp x20, x19, [sp, #-0x20]!
    0x58000070, // ldr x16, #0xc
    0xd61f0200, // br x16
    0xd503201f, // nop
    0x00000000, // (an address to go on at, written by the loader)
    0x00000000, // (an address to go on at, written by the loader)
    0xd101c3ff, // sub sp, sp, #0x70
    0xa9016ffc, // stp x28, x27, [sp, #0x10]
    0xa90267fa, // stp x26, x25, [sp, #0x20]
    0xa9035ff8, // stp x24, x23, [sp, #0x30]
    0xa90457f6, // stp x22, x21, [sp, #0x40]
    0xa9054ff4, // stp x20, x19, [sp, #0x50]
    0xa9067bfd, // stp x29, x30, [sp, #0x60]
    0x910183fd, // add x29, sp, #0x60
    0xaa0203f3, // mov x19, x2
    0xaa0103f4, // mov x20, x1
    0xf9400048, // ldr x8, [x2]
    0xf9400841, // ldr x1, [x2, #0x10]
    0xd63f0100, // blr x8
    0xaa0003f5, // mov x21, x0
    0xb9400a88, // ldr w8, [x20, #0x8]
    0x34000848, // cbz w8, 0x1f4
    0xd2800018, // mov x24, #0x0
    0x9100429a, // add x26, x20, #0x10
    0x9100629c, // add x28, x20, #0x18
    0x52800059, // mov w25, #0x2
    0xf90007fa, // str x26, [sp, #0x8]
    0x1400000c, // b 0x134
    0xf9400268, // ldr x8, [x19]
    0xf9401e61, // ldr x1, [x19, #0x38]
    0xaa1503e0, // mov x0, x21
    0xaa1603e2, // mov x2, x22
    0xd63f0100, // blr x8
    0x91000718, // add x24, x24, #0x1
    0xb9400a88, // ldr w8, [x20, #0x8]
    0x9100239c, // add x28, x28, #0x8
    0x91000739, // add x25, x25, #0x1
    0xeb08031f, // cmp x24, x8
    0x54000622, // b.hs 0x1f4
    0x8b180f48, // add x8, x26, x24, lsl #3
    0xb9400509, // ldr w9, [x8, #0x4]
    0x34ffff09, // cbz w9, 0x11c
    0xa9400269, // ldp x9, x0, [x19]
    0xf9400e61, // ldr x1, [x19, #0x18]
    0xb9400102, // ldr w2, [x8]
    0xd63f0120, // blr x9
    0xaa0003f6, // mov x22, x0
    0xf9400268, // ldr x8, [x19]
    0xf9401261, // ldr x1, [x19, #0x20]
    0xaa1503e0, // mov x0, x21
    0xaa1603e2, // mov x2, x22
    0xd63f0100, // blr x8
    0xf2401c1f, // tst x0, #0xff
    0x54fffd81, // b.ne 0x11c
    0x91000708, // add x8, x24, #0x1
    0xb9400a89, // ldr w9, [x20, #0x8]
    0xeb09011f, // cmp x8, x9
    0x54fffc62, // b.hs 0x108
    0x92800017, // mov x23, #-0x1
    0xaa1903fb, // mov x27, x25
    0xaa1c03fa, // mov x26, x28
    0xa9400268, // ldp x8, x0, [x19]
    0xf9400e61, // ldr x1, [x19, #0x18]
    0xb8408742, // ldr w2, [x26], #0x8
    0xd63f0100, // blr x8
    0xaa0003e2, // mov x2, x0
    0xf9400268, // ldr x8, [x19]
    0xf9401661, // ldr x1, [x19, #0x28]
    0xaa1503e0, // mov x0, x21
    0xd63f0100, // blr x8
    0x92f00008, // mov x8, #0x7fffffffffffffff
    0xeb08001f, // cmp x0, x8
    0x9a8002f7, // csel x23, x23, x0, eq
    0xb9400a88, // ldr w8, [x20, #0x8]
    0xeb08037f, // cmp x27, x8
    0x54000062, // b.hs 0x1d0
    0x9100077b, // add x27, x27, #0x1
    0xb7fffe17, // tbnz x23, #0x3f, 0x18c
    0xf94007fa, // ldr x26, [sp, #0x8]
    0xb7fff9b7, // tbnz x23, #0x3f, 0x108
    0xf9400268, // ldr x8, [x19]
    0xf9401a61, // ldr x1, [x19, #0x30]
    0xaa1503e0, // mov x0, x21
    0xaa1603e2, // mov x2, x22
    0xaa1703e3, // mov x3, x23
    0xd63f0100, // blr x8
    0x17ffffcb, // b 0x11c
    0xf9400262, // ldr x2, [x19]
    0xf9402261, // ldr x1, [x19, #0x40]
    0xaa1503e0, // mov x0, x21
    0xa9467bfd, // ldp x29, x30, [sp, #0x60]
    0xa9454ff4, // ldp x20, x19, [sp, #0x50]
    0xa94457f6, // ldp x22, x21, [sp, #0x40]
    0xa9435ff8, // ldp x24, x23, [sp, #0x30]
    0xa94267fa, // ldp x26, x25, [sp, #0x20]
    0xa9416ffc, // ldp x28, x27, [sp, #0x10]
    0x9101c3ff, // add sp, sp, #0x70
    0xd61f0040, // br x2
};

// Keeps the menu bar in sight while windows are kept: SkyLight's `SLSTransactionSetMenuBarSystemOverrideAlpha` (transaction, id, alpha), with which
// WindowManager fades the menu bar out for Mission Control, gets the alpha 1. The code stands 0x300 into the keeping code's page and reads its "keep";
// the jump (adrp, add, br) takes the function's first three instructions.
static const uint32_t menuBarStart[3] = {0xd503237f, 0x6dbd23e9, 0xa9014ff4};
static uint32_t menuBarCode[] = {
    0x1001e810, // adr x16, #0x3d00 (the keeping page)
    0xb9400611, // ldr w17, [x16, #4]
    0x34000051, // cbz w17, #8
    0x1e2e1000, // fmov s0, #1.0
    0xd503237f, // pacibsp
    0x6dbd23e9, // stp d9, d8, [sp, #-0x30]!
    0xa9014ff4, // stp x20, x19, [sp, #0x10]
    0x58000070, // ldr x16, #0xc
    0xd61f0200, // br x16
    0xd503201f, // nop
    0x00000000, 0x00000000, // (the address to go on at, written by the loader)
};
static const size_t menuBarOffset = 0x300, menuBarResume = 0x28;
static const size_t keepOrderEntry = 0x4, keepOrderResume = 0x70, keepListEntry = 0x80, keepListResume = 0xc8;
static const size_t keepSlot = 0x400;   // where the keeping code stands in its page

// The layout's Mission Control: the calls of the layout of grouped windows, of its packer and of the packer of single windows go through the code
// of `ZoneLayoutCode.c`, copied 0x1000 into the code page, each by way of a short jump into the padding.
static const mach_vm_address_t packCall = 0x229798, packFunction = 0x16054, packPadding = 0x70;
static const uint32_t packWords[3] = {0x4eab1d67, 0x97f7b22f, 0xaa1403e0};   // mov v7, v11; bl (the packer); mov x0, x20
static const mach_vm_address_t groupCall = 0x22d6b8, groupFunction = 0x22b178, groupPadding = 0x80;
static const uint32_t groupCallWords[3] = {0xaa1403e0, 0x97fff6b0, 0xaa0003f3};   // mov x0, x20; bl (the layout); mov x19, x0
static const mach_vm_address_t groupPackCall = 0x22bb74, groupPackFunction = 0x168d8, groupPackPadding = 0x90;
static const uint32_t groupPackWords[3] = {0x4ea31c67, 0x97f7ab59, 0xaa1703e0};   // mov v7, v3; bl (the packer); mov x0, x23
// The icon and name of an application's second zone (see `ZoneLayoutCode.c`): three reads of a window's serial number and two lookups by it.
static const mach_vm_address_t appKeyLoad = 0x1d8ad4, viewKeyLoad = 0x3aed14, windowKeyCall = 0x2318f4, iconFindCall = 0x13840c, nameFindCall = 0x2323f4,
                               windowKeyFunction = 0x6349c, appFindFunction = 0x451f8;
// The read of the serial number that becomes a grouped item's key (`str d0; ldr d0, [x8, #0x10]; str d0`), the window's record in x24.
static const mach_vm_address_t itemKeyLoad = 0x22d05c;
static const uint32_t itemKeyWords[3] = {0xfd005be0, 0xfd400900, 0xfd003fe0};
// The same for a single window's item (grouping off), after `bl`: `ldr d0, [sp, #0xc0]` and `stp d15, d0, [x10, #8]`.
static const mach_vm_address_t itemNumberLoad = 0x22d670;
static const uint32_t itemNumberWords[3] = {0x9400010d, 0xfd4063e0, 0x6d00814f};
static const uint32_t appKeyWords[3] = {0xb40001c8, 0x29426116, 0xf9400aa8}, viewKeyWords[3] = {0xfd400908, 0xf9400915, 0xf90033e0},
                      windowKeyWords[3] = {0xf94093e1, 0x97f8c6ea, 0xaa178297}, iconFindWords[3] = {0xaa1503e0, 0x97fc337b, 0x360002e1},
                      nameFindWords[3] = {0xaa1b03e0, 0x97f84b81, 0x360001e1};
// The call that draws a card of Mission Control (`SLSTransactionSetWindowTransform3D`): `mov x1, x19; bl; ldp`.
static const mach_vm_address_t cardDraw = 0x174dd4;
static const uint32_t cardDrawWords[3] = {0xaa1303e1, 0x940cad92, 0xa9497bfd};
// The animator's time since its last frame: `retab; fsub d8, d0, d1; adrp`.
static const mach_vm_address_t animatorStep = 0x15a7e4;
static const uint32_t animatorStepWords[3] = {0xd65f0fff, 0x1e613808, 0x90002588};

static pid_t processNamed(const char *name) {
    pid_t pids[4096];
    int count = proc_listallpids(pids, sizeof(pids));
    for (int i = 0; i < count; i++) {
        char found[64] = {0};
        proc_name(pids[i], found, sizeof(found));
        if (strcmp(found, name) == 0) return pids[i];
    }
    return 0;
}

static int imageInfos(task_t task, struct dyld_all_image_infos *all) {
    struct task_dyld_info dyld;
    mach_msg_type_number_t count = TASK_DYLD_INFO_COUNT;
    mach_vm_size_t read;
    return task_info(task, TASK_DYLD_INFO, (task_info_t)&dyld, &count) != KERN_SUCCESS ||
           mach_vm_read_overwrite(task, dyld.all_image_info_addr, sizeof(*all), (mach_vm_address_t)all, &read) != KERN_SUCCESS;
}

/// Where the main executable of the task starts: the first image dyld lists.
static mach_vm_address_t mainImage(task_t task, const struct dyld_all_image_infos *all) {
    struct dyld_image_info first;
    mach_vm_size_t read;
    if (mach_vm_read_overwrite(task, (mach_vm_address_t)all->infoArray, sizeof(first), (mach_vm_address_t)&first, &read) != KERN_SUCCESS) return 0;
    return (mach_vm_address_t)first.imageLoadAddress;
}

/// Whether the image is the binary the offsets are of.
static BOOL isKnownBinary(task_t task, mach_vm_address_t image) {
    struct mach_header_64 header;
    uint8_t commands[0x8000];
    mach_vm_size_t read;
    if (mach_vm_read_overwrite(task, image, sizeof(header), (mach_vm_address_t)&header, &read) != KERN_SUCCESS ||
        header.magic != MH_MAGIC_64 || header.sizeofcmds > sizeof(commands) ||
        mach_vm_read_overwrite(task, image + sizeof(header), header.sizeofcmds, (mach_vm_address_t)commands, &read) != KERN_SUCCESS) {
        return NO;
    }
    for (uint32_t at = 0, i = 0; i < header.ncmds && at + sizeof(struct uuid_command) <= header.sizeofcmds; i++) {
        const struct load_command *command = (const void *)(commands + at);
        if (command->cmd == LC_UUID) return memcmp(((const struct uuid_command *)command)->uuid, windowManagerUUID, 16) == 0;
        if (!command->cmdsize) break;
        at += command->cmdsize;
    }
    return NO;
}

/// Writes into code and makes it executable again, whether the write went through or not.
static int patch(task_t task, mach_vm_address_t at, const void *words, size_t size) {
    mach_vm_address_t page = at & ~(mach_vm_address_t)(PAGE - 1);
    if (mach_vm_protect(task, page, PAGE, FALSE, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) != KERN_SUCCESS) return 1;
    kern_return_t wrote = mach_vm_write(task, at, (vm_offset_t)words, (mach_msg_type_number_t)size);
    kern_return_t restored = mach_vm_protect(task, page, PAGE, FALSE, VM_PROT_READ | VM_PROT_EXECUTE);
    return wrote != KERN_SUCCESS || restored != KERN_SUCCESS;
}

/// Puts the code in once and gives where it stands; a WindowManager that has it already gives the same place again.
static int install(task_t task, mach_vm_address_t function, mach_vm_address_t *code_address) {
    uint32_t start[8];
    mach_vm_size_t read;
    if (mach_vm_read_overwrite(task, function, sizeof(frameFunctionStart), (mach_vm_address_t)start, &read) != KERN_SUCCESS) return 1;
    if (start[0] == 0x58000050 && start[1] == 0xd61f0200) {    // ldr x16, #8; br x16: ours
        memcpy(code_address, &start[2], sizeof(*code_address));
        return 0;
    }
    if (memcmp(start, frameFunctionStart, sizeof(frameFunctionStart)) != 0) return 3;
    mach_vm_address_t place = 0;
    if (mach_vm_allocate(task, &place, 3 * PAGE, VM_FLAGS_ANYWHERE) != KERN_SUCCESS) return 1;   // code, area page, card page
    uint64_t resume = function + 16;
    memcpy((uint8_t *)code + resumeOffset, &resume, sizeof(resume));
    uint32_t jump[4] = {0x58000050, 0xd61f0200, 0, 0};          // ldr x16, #8; br x16; .quad place
    memcpy(&jump[2], &place, sizeof(place));
    if (mach_vm_write(task, place, (vm_offset_t)code, sizeof(code)) != KERN_SUCCESS ||
        mach_vm_protect(task, place, PAGE, FALSE, VM_PROT_READ | VM_PROT_EXECUTE) != KERN_SUCCESS ||
        patch(task, function, jump, sizeof(jump))) {
        return 1;
    }
    *code_address = place;
    return 0;
}

#define STRIPPED(pointer) ((uint64_t)__builtin_ptrauth_strip((void *)(pointer), ptrauth_key_asia))
#define SELECTOR(name) ((uint64_t)(uintptr_t)sel_getName(sel_registerName(name)))   // a selector is its name's address

/// Writes the keeping code at `keepSlot` in its page (its two `adr x9` reach the next page, its jumps go on in the two functions), then the page's
/// first two words, which jump to it: the list function's jump (adrp, br) reaches the page's start, the order function's jump its second word.
static int writeKeeping(task_t task, mach_vm_address_t place, uint64_t resumeOrder, uint64_t resumeList) {
    const size_t entries[2] = {keepOrderEntry, keepListEntry};
    for (int i = 0; i < 2; i++) {
        int64_t delta = PAGE - (int64_t)(keepSlot + entries[i]);
        keepCode[entries[i] / 4] = 0x10000009 | (uint32_t)((delta & 3) << 29) | (uint32_t)(((delta >> 2) & 0x7ffff) << 5);   // adr x9, delta
    }
    memcpy((uint8_t *)keepCode + keepOrderResume, &resumeOrder, sizeof(resumeOrder));
    memcpy((uint8_t *)keepCode + keepListResume, &resumeList, sizeof(resumeList));
    uint32_t jumps[2] = {0x14000000 | (uint32_t)((keepSlot + keepListEntry) >> 2), 0x14000000 | (uint32_t)((keepSlot + keepOrderEntry - 4) >> 2)};   // b, b
    return patch(task, place + keepSlot, keepCode, sizeof(keepCode)) || patch(task, place, jumps, sizeof(jumps));
}

/// Puts the keeping code in once and gives where it stands (its page); a WindowManager that has it already gives the same page again. The list
/// function's jump (adrp, br) reaches 4 GB only, so the code is put near SkyLight, on a page boundary.
static int installKeeping(task_t task, mach_vm_address_t image, mach_vm_address_t *code_address) {
    mach_vm_address_t order = image + orderFunction, list = STRIPPED(dlsym(RTLD_DEFAULT, "SLSTransactionSetGlobalVisibleWindowList"));
    uint32_t a[4], b[2];
    mach_vm_size_t read;
    if (!list || mach_vm_read_overwrite(task, order, sizeof(a), (mach_vm_address_t)a, &read) != KERN_SUCCESS ||
        mach_vm_read_overwrite(task, list, sizeof(b), (mach_vm_address_t)b, &read) != KERN_SUCCESS) {
        return 1;
    }
    uint64_t resumeOrder = order + 16, resumeList = list + 8;
    if (a[0] == 0x58000050 && a[1] == 0xd61f0200 && b[1] == 0xd61f0200) {   // ours
        uint64_t entry;
        memcpy(&entry, &a[2], sizeof(entry));
        *code_address = entry & ~(mach_vm_address_t)(PAGE - 1);
        return 0;
    }
    if (memcmp(a, orderFunctionStart, sizeof(a)) != 0 || memcmp(b, visibleListStart, sizeof(b)) != 0) return 3;
    mach_vm_address_t place = 0;
    for (int64_t step = -0xE0000000LL; step < 0xE0000000LL && !place; step += 0x4000000) {
        mach_vm_address_t near = (list + step) & ~(mach_vm_address_t)(PAGE - 1);
        if (mach_vm_allocate(task, &near, 2 * PAGE, VM_FLAGS_FIXED) == KERN_SUCCESS) place = near;
    }
    if (!place) return 1;
    // The same shared cache is in every process: what is found here is right in WindowManager too.
    uint64_t calls[9] = {
        STRIPPED(dlsym(RTLD_DEFAULT, "objc_msgSend")), (uint64_t)objc_getClass("NSNumber"), SELECTOR("mutableCopy"),
        SELECTOR("numberWithUnsignedInt:"), SELECTOR("containsObject:"), SELECTOR("indexOfObject:"),
        SELECTOR("insertObject:atIndex:"), SELECTOR("addObject:"), SELECTOR("autorelease"),
    };
    uint32_t orderJump[4] = {0x58000050, 0xd61f0200, 0, 0};   // ldr x16, #8; br x16; .quad entry
    uint64_t entry = place + keepOrderEntry;
    memcpy(&orderJump[2], &entry, sizeof(entry));
    int64_t pages = (int64_t)((place >> 12) - (list >> 12));
    uint32_t listJump[2] = {0x90000010 | (uint32_t)((pages & 3) << 29) | (uint32_t)(((pages >> 2) & 0x7ffff) << 5), 0xd61f0200};   // adrp x16; br x16
    if (writeKeeping(task, place, resumeOrder, resumeList) ||
        mach_vm_write(task, place + PAGE + 0x1000, (vm_offset_t)calls, sizeof(calls)) != KERN_SUCCESS ||
        patch(task, order, orderJump, sizeof(orderJump)) || patch(task, list, listJump, sizeof(listJump))) {
        return 1;
    }
    *code_address = place;
    return 0;
}

/// Puts the reveal code next to the area code once; a WindowManager that has it already is left as it is.
static int installReveal(task_t task, mach_vm_address_t function, mach_vm_address_t area_code) {
    uint32_t start[4];
    mach_vm_size_t read;
    if (mach_vm_read_overwrite(task, function, sizeof(start), (mach_vm_address_t)start, &read) != KERN_SUCCESS) return 1;
    if (start[0] == 0x58000050 && start[1] == 0xd61f0200) return 0;   // ours
    if (memcmp(start, revealFunctionStart, sizeof(start)) != 0) return 3;
    uint64_t helper = function - revealFunction + revealHelper, resume = function + 16, entry = area_code + revealOffset;
    memcpy((uint8_t *)revealCode + revealHelperAt, &helper, sizeof(helper));
    memcpy((uint8_t *)revealCode + revealResume, &resume, sizeof(resume));
    uint32_t jump[4] = {0x58000050, 0xd61f0200, 0, 0};   // ldr x16, #8; br x16; .quad entry
    memcpy(&jump[2], &entry, sizeof(entry));
    return patch(task, entry, revealCode, sizeof(revealCode)) || patch(task, function, jump, sizeof(jump));
}

/// Puts the desktop test next to the area code once; a WindowManager that has it already is left as it is.
static int installSpaces(task_t task, mach_vm_address_t image, mach_vm_address_t area_code) {
    uint32_t words[4], padding[4];
    mach_vm_size_t read;
    mach_vm_address_t test = image + spaceTest, near = image + spacePadding, entry = area_code + spaceOffset;
    if (mach_vm_read_overwrite(task, test, sizeof(words), (mach_vm_address_t)words, &read) != KERN_SUCCESS ||
        mach_vm_read_overwrite(task, near, sizeof(padding), (mach_vm_address_t)padding, &read) != KERN_SUCCESS) {
        return 1;
    }
    if (memcmp(words, spaceTestWords, 12) != 0) return 3;
    if ((words[3] & 0xfc000000) == 0x14000000 && padding[0] == 0x58000050) return 0;   // b: ours
    if (words[3] != spaceTestWords[3] || padding[0] || padding[1] || padding[2] || padding[3]) return 3;
    uint64_t matched = image + spaceMatched, skipped = image + spaceSkipped;
    memcpy((uint8_t *)spaceCode + spaceMatchedAt, &matched, sizeof(matched));
    memcpy((uint8_t *)spaceCode + spaceSkippedAt, &skipped, sizeof(skipped));
    uint32_t jump[4] = {0x58000050, 0xd61f0200, 0, 0};   // ldr x16, #8; br x16; .quad entry
    memcpy(&jump[2], &entry, sizeof(entry));
    uint32_t branch = 0x14000000 | (uint32_t)(((int64_t)(near - (test + 12)) >> 2) & 0x3ffffff);   // b near
    return patch(task, entry, spaceCode, sizeof(spaceCode)) || patch(task, near, jump, sizeof(jump)) ||
           patch(task, test + 12, &branch, sizeof(branch));
}

/// Puts the display list next to the area code once; a WindowManager that has it already is left as it is.
static int installDisplays(task_t task, mach_vm_address_t image, mach_vm_address_t area_code) {
    uint32_t start[4];
    mach_vm_size_t read;
    mach_vm_address_t function = image + displaysFunction, entry = area_code + displaysOffset;
    if (mach_vm_read_overwrite(task, function, sizeof(start), (mach_vm_address_t)start, &read) != KERN_SUCCESS) return 1;
    if (start[0] == 0x58000050 && start[1] == 0xd61f0200) return 0;   // ours
    if (memcmp(start, displaysFunctionStart, sizeof(start)) != 0) return 3;
    size_t filter = (size_t)(STRIPPED(zoneLeaveOutDisplays) - (uint64_t)zonesStart);
    uint64_t calls[4] = {image + displaysValues, image + displaysSort, image + displaysRelease, area_code + zonesOffset + filter};
    memcpy((uint8_t *)displaysCode + displaysValuesAt, calls, sizeof(calls));
    uint32_t jump[4] = {0x58000050, 0xd61f0200, 0, 0};   // ldr x16, #8; br x16; .quad entry
    memcpy(&jump[2], &entry, sizeof(entry));
    // The filter is in place before anything reaches it.
    return patch(task, area_code + zonesOffset + filter, zonesStart + filter, (size_t)(zonesEnd - zonesStart) - filter) ||
           patch(task, entry, displaysCode, sizeof(displaysCode)) || patch(task, function, jump, sizeof(jump));
}

/// Puts the alpha test next to the area code once; a WindowManager that has it already is left as it is.
static int installAlpha(task_t task, mach_vm_address_t image, mach_vm_address_t area_code) {
    uint32_t words[4], padding[4];
    mach_vm_size_t read;
    mach_vm_address_t test = image + alphaTest, near = image + spacePadding + alphaPadding, entry = area_code + alphaOffset;
    if (mach_vm_read_overwrite(task, test, sizeof(words), (mach_vm_address_t)words, &read) != KERN_SUCCESS ||
        mach_vm_read_overwrite(task, near, sizeof(padding), (mach_vm_address_t)padding, &read) != KERN_SUCCESS) {
        return 1;
    }
    if (memcmp(words, alphaTestWords, 12) != 0) return 3;
    if ((words[3] & 0xfc000000) == 0x14000000 && padding[0] == 0x58000050) return 0;   // b: ours
    if (words[3] != alphaTestWords[3] || padding[0] || padding[1] || padding[2] || padding[3]) return 3;
    uint64_t back = test + 16, skipped = image + alphaSkipped;
    memcpy((uint8_t *)alphaCode + alphaBackAt, &back, sizeof(back));
    memcpy((uint8_t *)alphaCode + alphaSkippedAt, &skipped, sizeof(skipped));
    uint32_t jump[4] = {0x58000050, 0xd61f0200, 0, 0};   // ldr x16, #8; br x16; .quad entry
    memcpy(&jump[2], &entry, sizeof(entry));
    uint32_t branch = 0x14000000 | (uint32_t)(((int64_t)(near - (test + 12)) >> 2) & 0x3ffffff);   // b near
    return patch(task, entry, alphaCode, sizeof(alphaCode)) || patch(task, near, jump, sizeof(jump)) ||
           patch(task, test + 12, &branch, sizeof(branch));
}

/// Puts the labels' test next to the area code once; a WindowManager that has it already is left as it is.
static int installLabels(task_t task, mach_vm_address_t image, mach_vm_address_t area_code) {
    uint32_t words[4], padding[4];
    mach_vm_size_t read;
    mach_vm_address_t call = image + labelsCall, near = image + spacePadding + labelsPadding, entry = area_code + labelsOffset;
    if (mach_vm_read_overwrite(task, call - 8, sizeof(words), (mach_vm_address_t)words, &read) != KERN_SUCCESS ||
        mach_vm_read_overwrite(task, near, sizeof(padding), (mach_vm_address_t)padding, &read) != KERN_SUCCESS) {
        return 1;
    }
    if (words[0] != labelsWords[0] || words[1] != labelsWords[1] || words[3] != labelsWords[3]) return 3;
    uint32_t branch = 0x94000000 | (uint32_t)(((int64_t)(near - call) >> 2) & 0x3ffffff);   // bl near
    if (words[2] == branch && padding[0] == 0x58000050) return 0;   // ours
    if (words[2] != labelsWords[2] || padding[0] || padding[1] || padding[2] || padding[3]) return 3;
    uint64_t unionAddress = image + labelsUnion;
    memcpy((uint8_t *)labelsCode + labelsUnionAt, &unionAddress, sizeof(unionAddress));
    uint32_t jump[4] = {0x58000050, 0xd61f0200, 0, 0};   // ldr x16, #8; br x16; .quad entry
    memcpy(&jump[2], &entry, sizeof(entry));
    return patch(task, entry, labelsCode, sizeof(labelsCode)) || patch(task, near, jump, sizeof(jump)) ||
           patch(task, call, &branch, sizeof(branch));
}

/// Puts a call to a short jump in the padding in place of one instruction, the code it reaches next to the area code, once; a WindowManager that has
/// it already is left as it is. `words` are the instruction and the ones before and after it.
static int installCall(task_t task, mach_vm_address_t image, mach_vm_address_t site, const uint32_t words[3], mach_vm_address_t near,
                       mach_vm_address_t entry, const void *code, size_t size) {
    uint32_t found[3], padding[4];
    mach_vm_size_t read;
    if (mach_vm_read_overwrite(task, image + site - 4, sizeof(found), (mach_vm_address_t)found, &read) != KERN_SUCCESS ||
        mach_vm_read_overwrite(task, near, sizeof(padding), (mach_vm_address_t)padding, &read) != KERN_SUCCESS) {
        return 1;
    }
    if (found[0] != words[0] || found[2] != words[2]) return 3;
    uint32_t call = 0x94000000 | (uint32_t)(((int64_t)(near - (image + site)) >> 2) & 0x3ffffff);   // bl near
    if (found[1] == call && padding[0] == 0x58000050) return 0;   // ours
    if (found[1] != words[1] || padding[0] || padding[1] || padding[2] || padding[3]) return 3;
    uint32_t jump[4] = {0x58000050, 0xd61f0200, 0, 0};   // ldr x16, #8; br x16; .quad entry
    memcpy(&jump[2], &entry, sizeof(entry));
    return patch(task, entry, code, size) || patch(task, near, jump, sizeof(jump)) || patch(task, image + site, &call, sizeof(call));
}

/// The colour of the frame of the card under the pointer.
static int installHighlight(task_t task, mach_vm_address_t image, mach_vm_address_t area_code) {
    uint64_t create = image + colorCreate;
    memcpy((uint8_t *)colorCode + colorCreateAt, &create, sizeof(create));
    return installCall(task, image, colorLoad, colorWords, image + spacePadding + colorPadding, area_code + colorOffset, colorCode, sizeof(colorCode));
}

/// The arrow keys' frame: the cards' monitor's context kept and marked events handed to it.
static int installCards(task_t task, mach_vm_address_t image, mach_vm_address_t area_code) {
    uint64_t retain = STRIPPED(dlsym(RTLD_DEFAULT, "swift_retain")), release = STRIPPED(dlsym(RTLD_DEFAULT, "swift_release")),
             field = STRIPPED(dlsym(RTLD_DEFAULT, "CGEventGetIntegerValueField")), handler = image + cardHandler, maker = image + cardMaker;
    if (!retain || !release || !field) return 1;
    uint32_t found[2];
    mach_vm_size_t read;
    if (mach_vm_read_overwrite(task, maker - 4, sizeof(found), (mach_vm_address_t)found, &read) != KERN_SUCCESS) return 1;
    if (memcmp(found, cardMakerWords, sizeof(found)) != 0) return 3;
    memcpy((uint8_t *)cardCaptureCode + cardMakerAt, &maker, sizeof(maker));
    memcpy((uint8_t *)cardCaptureCode + cardRetainAt, &retain, sizeof(retain));
    memcpy((uint8_t *)cardCaptureCode + cardReleaseAt, &release, sizeof(release));
    memcpy((uint8_t *)cardRouteCode + cardFieldAt, &field, sizeof(field));
    memcpy((uint8_t *)cardRouteCode + cardHandlerAt, &handler, sizeof(handler));
    int result = installCall(task, image, cardCapture, cardCaptureWords, image + spacePadding + cardCapturePadding, area_code + cardCaptureOffset,
                             cardCaptureCode, sizeof(cardCaptureCode));
    size_t at = (size_t)(STRIPPED(zoneRouteEntry) - (uint64_t)zonesStart);
    return result ?: patch(task, area_code + cardRouteOffset, cardRouteCode, sizeof(cardRouteCode))
                 ?: installCall(task, image, cardRoute, cardRouteWords, image + spacePadding + cardRoutePadding, area_code + zonesOffset + at,
                                zonesStart + at, (size_t)(zonesEnd - zonesStart) - at);
}

/// The cards' scroll: the system's functions told to the card page, then the call that draws a card pointed at ours.
static int installScroll(task_t task, mach_vm_address_t image, mach_vm_address_t area_code) {
    const char *names[6] = {"SLSTransactionSetWindowTransform3D", "SLSTransactionCreate", "SLSTransactionCommit", "CFRelease", "SLSMainConnectionID",
                            "CGEventGetIntegerValueField"};
    uint64_t functions[6];
    for (int i = 0; i < 6; i++) if (!(functions[i] = STRIPPED(dlsym(RTLD_DEFAULT, names[i])))) return 1;
    if (mach_vm_write(task, area_code + 2 * PAGE, (vm_offset_t)functions, sizeof(functions)) != KERN_SUCCESS) return 1;
    size_t at = (size_t)(STRIPPED(zoneCardTransform) - (uint64_t)zonesStart);
    int result = installCall(task, image, cardDraw, cardDrawWords, image + spacePadding + 0xf0, area_code + zonesOffset + at, zonesStart + at,
                             (size_t)(zonesEnd - zonesStart) - at);
    size_t step = (size_t)(STRIPPED(zoneAnimatorStep) - (uint64_t)zonesStart);
    return result ?: installCall(task, image, animatorStep, animatorStepWords, image + spacePadding - 0x10, area_code + zonesOffset + step,
                                 zonesStart + step, (size_t)(zonesEnd - zonesStart) - step);
}

/// The zones' layout: the system's functions told to the area page, then its three calls pointed at ours.
static int installZones(task_t task, mach_vm_address_t image, mach_vm_address_t area_code) {
    uint64_t functions[3] = {image + packFunction, image + groupPackFunction, image + groupFunction};
    if (mach_vm_write(task, area_code + PAGE + __builtin_offsetof(ZoneLayoutPage, packWindows), (vm_offset_t)functions, sizeof(functions)) != KERN_SUCCESS) return 1;
    uint64_t tagged[2] = {image + windowKeyFunction, image + appFindFunction};
    if (mach_vm_write(task, area_code + PAGE + __builtin_offsetof(ZoneLayoutPage, windowKey), (vm_offset_t)tagged, sizeof(tagged)) != KERN_SUCCESS) return 1;
    const struct { mach_vm_address_t site, padding; const uint32_t *words; uint64_t entry; } calls[] = {
        {groupPackCall, groupPackPadding, groupPackWords, STRIPPED(zoneGroupsEntry)},
        {groupCall, groupPadding, groupCallWords, STRIPPED(zoneGroupLayout)},
        {packCall, packPadding, packWords, STRIPPED(zoneWindowsEntry)},
        // The lookups first: with only some of these in, a second zone's card lacks its icon or name, never more.
        {iconFindCall, 0xa0, iconFindWords, STRIPPED(zoneUntagIcon)},
        {nameFindCall, 0xb0, nameFindWords, STRIPPED(zoneUntagName)},
        {appKeyLoad, 0xc0, appKeyWords, STRIPPED(zoneTagAppKey)},
        {viewKeyLoad, 0xd0, viewKeyWords, STRIPPED(zoneTagViewKey)},
        {windowKeyCall, 0xe0, windowKeyWords, STRIPPED(zoneTagWindowKey)},
    };
    // The 17th slot, below the others: the first sixteen are taken.
    size_t item = (size_t)(STRIPPED(zoneTagItemKey) - (uint64_t)zonesStart);
    int tagging = installCall(task, image, itemKeyLoad, itemKeyWords, image + spacePadding - 0x20, area_code + zonesOffset + item, zonesStart + item,
                              (size_t)(zonesEnd - zonesStart) - item);
    if (tagging) return tagging;
    size_t number = (size_t)(STRIPPED(zoneNumberItem) - (uint64_t)zonesStart);
    tagging = installCall(task, image, itemNumberLoad, itemNumberWords, image + spacePadding - 0x30, area_code + zonesOffset + number, zonesStart + number,
                          (size_t)(zonesEnd - zonesStart) - number);
    if (tagging) return tagging;
    for (size_t i = 0; i < sizeof(calls) / sizeof(calls[0]); i++) {
        size_t at = (size_t)(calls[i].entry - (uint64_t)zonesStart);
        int result = installCall(task, image, calls[i].site, calls[i].words, image + spacePadding + calls[i].padding, area_code + zonesOffset + at,
                                 zonesStart + at, (size_t)(zonesEnd - zonesStart) - at);
        if (result) return result;
    }
    return 0;
}

/// Puts the gesture's test in front of its update handler once; a WindowManager that has it already is left as it is.
static int installGesture(task_t task, mach_vm_address_t image, mach_vm_address_t area_code) {
    uint32_t words[3], padding[4];
    mach_vm_size_t read;
    mach_vm_address_t handler = image + gestureHandler, near = image + spacePadding + gesturePadding, entry = area_code + gestureOffset;
    if (mach_vm_read_overwrite(task, handler, sizeof(words), (mach_vm_address_t)words, &read) != KERN_SUCCESS ||
        mach_vm_read_overwrite(task, near, sizeof(padding), (mach_vm_address_t)padding, &read) != KERN_SUCCESS) {
        return 1;
    }
    if (words[1] != gestureWords[1] || words[2] != gestureWords[2]) return 3;
    uint32_t branch = 0x14000000 | (uint32_t)(((int64_t)(near - handler) >> 2) & 0x3ffffff);   // b near
    if (words[0] == branch && padding[0] == 0x58000050) return 0;   // ours
    if (words[0] != gestureWords[0] || padding[0] || padding[1] || padding[2] || padding[3]) return 3;
    // What the gate calls to ask the payload for the zone (the same shared cache in every process), the name before its address: the gate calls
    // only once there is an address.
    static const char name[] = "dev.paneflip.dockPayload.gesture";
    uint64_t post = STRIPPED(dlsym(RTLD_DEFAULT, "notify_post"));
    if (!post || mach_vm_write(task, area_code + PAGE + gestureNameAt, (vm_offset_t)name, sizeof(name)) != KERN_SUCCESS ||
        mach_vm_write(task, area_code + PAGE + gesturePostAt, (vm_offset_t)&post, sizeof(post)) != KERN_SUCCESS) {
        return 1;
    }
    uint64_t page = image + gesturePage, resume = handler + 4;
    memcpy((uint8_t *)gestureCode + gesturePageAt, &page, sizeof(page));
    memcpy((uint8_t *)gestureCode + gestureResumeAt, &resume, sizeof(resume));
    uint32_t jump[4] = {0x58000050, 0xd61f0200, 0, 0};   // ldr x16, #8; br x16; .quad entry
    memcpy(&jump[2], &entry, sizeof(entry));
    return patch(task, entry, gestureCode, sizeof(gestureCode)) || patch(task, near, jump, sizeof(jump)) ||
           patch(task, handler, &branch, sizeof(branch));
}

/// Puts the menu bar code into the keeping code's page once; a WindowManager that has it already is left as it is.
static int installMenuBar(task_t task, mach_vm_address_t keeping) {
    mach_vm_address_t function = STRIPPED(dlsym(RTLD_DEFAULT, "SLSTransactionSetMenuBarSystemOverrideAlpha"));
    uint32_t start[3];
    mach_vm_size_t read;
    if (!function || mach_vm_read_overwrite(task, function, sizeof(start), (mach_vm_address_t)start, &read) != KERN_SUCCESS) return 1;
    if (start[1] == 0x910c0210 && start[2] == 0xd61f0200) return 0;   // ours
    if (memcmp(start, menuBarStart, sizeof(start)) != 0) return 3;
    uint64_t resume = function + 12;
    memcpy((uint8_t *)menuBarCode + menuBarResume, &resume, sizeof(resume));
    int64_t pages = (int64_t)((keeping >> 12) - (function >> 12));
    uint32_t jump[3] = {0x90000010 | (uint32_t)((pages & 3) << 29) | (uint32_t)(((pages >> 2) & 0x7ffff) << 5), 0x910c0210, 0xd61f0200};   // adrp x16; add x16, x16, #0x300; br x16
    return patch(task, keeping + menuBarOffset, menuBarCode, sizeof(menuBarCode)) || patch(task, function, jump, sizeof(jump));
}

/// Maps a WindowManager page into the Dock and gives its address there.
static mach_vm_address_t share(task_t dock, task_t windowManager, mach_vm_address_t page) {
    mach_vm_address_t inDock = 0;
    vm_prot_t current, maximum;
    if (mach_vm_remap(dock, &inDock, PAGE, 0, VM_FLAGS_ANYWHERE, windowManager, page, FALSE, &current, &maximum, VM_INHERIT_SHARE) != KERN_SUCCESS) return 0;
    return inDock;
}

/// Whether the SkyLight functions the code goes into start as known, or are ours already.
static BOOL isKnownSkyLight(task_t task, mach_vm_address_t list, mach_vm_address_t menuBar) {
    uint32_t a[2], b[3];
    mach_vm_size_t read;
    if (!list || !menuBar || mach_vm_read_overwrite(task, list, sizeof(a), (mach_vm_address_t)a, &read) != KERN_SUCCESS ||
        mach_vm_read_overwrite(task, menuBar, sizeof(b), (mach_vm_address_t)b, &read) != KERN_SUCCESS) {
        return NO;
    }
    return (a[1] == 0xd61f0200 || memcmp(a, visibleListStart, sizeof(a)) == 0) &&
           ((b[1] == 0x910c0210 && b[2] == 0xd61f0200) || memcmp(b, menuBarStart, sizeof(b)) == 0);
}

typedef struct { mach_vm_address_t start; size_t size; } Overwritten;

/// Whether a thread of the stopped task stands, or returns, inside bytes about to be overwritten (their first instruction is fine); also when it
/// cannot be told. Only the jumps of more than one instruction can be torn; the other sites are one word.
static BOOL threadInside(task_t task, const Overwritten *ranges, size_t count) {
    thread_act_array_t threads;
    mach_msg_type_number_t total = 0;
    if (task_threads(task, &threads, &total) != KERN_SUCCESS) return YES;
    BOOL inside = NO;
    for (mach_msg_type_number_t t = 0; t < total; t++) {
        arm_thread_state64_t state;
        mach_msg_type_number_t size = ARM_THREAD_STATE64_COUNT;
        if (thread_get_state(threads[t], ARM_THREAD_STATE64, (thread_state_t)&state, &size) != KERN_SUCCESS) inside = YES;
        else {
            uint64_t pc = STRIPPED(state.__opaque_pc), lr = STRIPPED(state.__opaque_lr);
            for (size_t i = 0; i < count; i++) {
                uint64_t start = ranges[i].start, end = start + ranges[i].size;
                if ((pc > start && pc < end) || (lr > start && lr < end)) inside = YES;
            }
        }
        mach_port_deallocate(mach_task_self(), threads[t]);
    }
    vm_deallocate(mach_task_self(), (vm_address_t)threads, total * sizeof(*threads));
    return inside;
}

static int installAll(task_t task, mach_vm_address_t image, mach_vm_address_t *codeAddress, mach_vm_address_t *keepAddress) {
    int result = install(task, image + frameFunction, codeAddress);
    if (result == 0) result = installReveal(task, image + revealFunction, *codeAddress);
    if (result == 0) result = installSpaces(task, image, *codeAddress);
    if (result == 0) result = installDisplays(task, image, *codeAddress);
    if (result == 0) result = installAlpha(task, image, *codeAddress);
    if (result == 0) result = installLabels(task, image, *codeAddress);
    if (result == 0) result = installHighlight(task, image, *codeAddress);
    if (result == 0) result = installGesture(task, image, *codeAddress);
    if (result == 0) result = installScroll(task, image, *codeAddress);
    if (result == 0) result = installCards(task, image, *codeAddress);
    if (result == 0) result = installZones(task, image, *codeAddress);
    if (result == 0) result = installKeeping(task, image, keepAddress);
    if (result == 0) result = installMenuBar(task, *keepAddress);
    return result;
}

int main(void) {
    @autoreleasepool {
        pid_t windowManager = processNamed("WindowManager"), dock = processNamed("Dock");
        task_t windowManagerTask, dockTask;
        if (!windowManager || !dock ||
            task_for_pid(mach_task_self(), windowManager, &windowManagerTask) != KERN_SUCCESS ||
            task_for_pid(mach_task_self(), dock, &dockTask) != KERN_SUCCESS) {
            fprintf(stderr, "could not reach WindowManager and the Dock\n");
            return 1;
        }
        // Loaded before WindowManager is stopped; the same shared cache is in both processes, so what is found here is right there.
        dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW);
        dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW);
        mach_vm_address_t list = STRIPPED(dlsym(RTLD_DEFAULT, "SLSTransactionSetGlobalVisibleWindowList")),
                          menuBar = STRIPPED(dlsym(RTLD_DEFAULT, "SLSTransactionSetMenuBarSystemOverrideAlpha"));
        struct dyld_all_image_infos own, theirs;
        if (imageInfos(mach_task_self(), &own) || imageInfos(windowManagerTask, &theirs)) return 1;
        mach_vm_address_t image = mainImage(windowManagerTask, &theirs), codeAddress = 0, keepAddress = 0;
        if (!image) return 1;
        if (!isKnownBinary(windowManagerTask, image) || own.sharedCacheBaseAddress != theirs.sharedCacheBaseAddress ||
            memcmp(own.sharedCacheUUID, theirs.sharedCacheUUID, 16) != 0 || !isKnownSkyLight(windowManagerTask, list, menuBar)) {
            fprintf(stderr, "unknown WindowManager\n");
            return 3;
        }
        const Overwritten ranges[] = {
            {image + frameFunction, 16}, {image + revealFunction, 16}, {image + displaysFunction, 16}, {image + orderFunction, 16},
            {list, 8}, {menuBar, 12},
        };
        // Nothing but the writes while WindowManager is stopped (no output, no files). The token goes with this process, which lets it run again,
        // and so does the alarm for a call that never comes back.
        alarm(10);
        int result = 1;
        for (int attempt = 0; attempt < 50; attempt++) {
            task_suspension_token_t stopped;
            if (task_suspend2(windowManagerTask, &stopped) != KERN_SUCCESS) break;
            BOOL inside = threadInside(windowManagerTask, ranges, sizeof(ranges) / sizeof(ranges[0]));
            if (!inside) result = installAll(windowManagerTask, image, &codeAddress, &keepAddress);
            task_resume2(stopped);
            if (!inside) break;
            usleep(10000);
        }
        alarm(0);
        if (result != 0) {
            fprintf(stderr, result == 3 ? "unknown WindowManager\n" : "could not put the area into WindowManager\n");
            return result;
        }
        NSString *file = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PaneFlip/Dock/area"];
        // The same Dock and WindowManager share the pages already: a second share would only leave more mappings in the Dock.
        NSString *prefix = [NSString stringWithFormat:@"%d %d ", dock, windowManager];
        NSString *old = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil];
        if ([old hasPrefix:prefix] && [old componentsSeparatedByString:@" "].count == 4) return 0;
        mach_vm_address_t areaInDock = share(dockTask, windowManagerTask, codeAddress + PAGE),
                          keepInDock = share(dockTask, windowManagerTask, keepAddress + PAGE);
        if (!areaInDock || !keepInDock) {
            fprintf(stderr, "could not share the pages with the Dock\n");
            return 1;
        }
        // The payload reads it: the Dock and the WindowManager it belongs to, and the pages' addresses in that Dock (area, keeping).
        NSString *text = [NSString stringWithFormat:@"%@%llx %llx\n", prefix, areaInDock, keepInDock];
        if (![text writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil]) return 1;
        // A new Dock's payload gives back what the Dock before it held (it found no pages when it started).
        notify_post("dev.paneflip.dockPayload.area");
        return 0;
    }
}
