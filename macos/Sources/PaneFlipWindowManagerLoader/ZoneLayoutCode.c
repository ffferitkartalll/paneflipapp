// Lays the windows of every zone out inside that zone, all at once (the layout's Mission Control). These functions never run in the loader: it
// copies their section (__TEXT,__zones) into WindowManager, 0x1000 into the code page whose next page is the area page. So they call nothing by
// name, hold no constant outside the section and use no global (`project.yml` gives this file the flags for that); the system's functions are
// read from the page. While no zones are listed (a single zone's Mission Control) each one is the plain call.
#include <ptrauth.h>
#include "ZoneLayoutCode.h"
#pragma clang diagnostic ignored "-Wcomma"

#define ZONES __attribute__((section("__TEXT,__zones,regular,pure_instructions")))
#define INLINE static inline __attribute__((always_inline))

typedef struct { double x, y, w, h; } Rect;
// The packer of single windows and the one of groups: rects in and out, the area twice in d0-d7, the rest on the stack.
typedef void PackWindows(Rect *, long, double, double, double, double, double, double, double, double, double, double, double, double, double);
typedef void PackGroups(Rect *, uint32_t *, long, double, double, double, double, double, double, double, double, double);
typedef Layout GroupLayout(char *, double, double, double, double, double, double);

INLINE ZoneLayoutPage *page(void) {
    uintptr_t here;
    __asm__("adr %0, ." : "=r"(here));
    return (ZoneLayoutPage *)((here & ~(uintptr_t)0x3fff) + 0x4000);
}

INLINE void *callable(uint64_t address) { return ptrauth_sign_unauthenticated((void *)address, ptrauth_key_function_pointer, 0); }

INLINE int laidOutByZone(const ZoneLayoutPage *p) { return p->on && p->zoneCount && p->zoneCount <= zoneLimit; }

/// The zone of the listed window that stands closest to `r`.
INLINE uint32_t zoneOf(ZoneLayoutPage *p, const double *r) {
    uint32_t zone = 0, count = p->windowCount <= windowLimit ? p->windowCount : 0;
    double best = 1e300;
    for (uint32_t i = 0; i < count; i++) {
        double off = __builtin_fabs(p->windows[i].x - r[0]) + __builtin_fabs(p->windows[i].y - r[1])
                   + __builtin_fabs(p->windows[i].w - r[2]) + __builtin_fabs(p->windows[i].h - r[3]);
        if (off < best) { best = off; zone = p->windows[i].zone; }
    }
    if (best < 2) p->matched++;
    return zone < p->zoneCount ? zone : 0;
}

/// The rects moved together inside the area, as the system moves a window inside its own (centred when larger).
INLINE void bringInside(Rect *r, long count, Rect area) {
    double left = r[0].x, top = r[0].y, right = left + r[0].w, bottom = top + r[0].h;
    for (long i = 1; i < count; i++) {
        left = __builtin_fmin(left, r[i].x), top = __builtin_fmin(top, r[i].y);
        right = __builtin_fmax(right, r[i].x + r[i].w), bottom = __builtin_fmax(bottom, r[i].y + r[i].h);
    }
    double w = right - left, h = bottom - top;
    double x = w > area.w ? area.x + (area.w - w) / 2 : __builtin_fmax(area.x, __builtin_fmin(left, area.x + area.w - w));
    double y = h > area.h ? area.y + (area.h - h) / 2 : __builtin_fmax(area.y, __builtin_fmin(top, area.y + area.h - h));
    for (long i = 0; i < count; i++) r[i].x += x - left, r[i].y += y - top;
}

// WindowManager lays a display's cards out, the mark of `zone` among them: noted for the payload, which asks again for a layout that was not made.
// Held cards wait for the layout a scroll ends with, and its animator's next frame finishes it.
INLINE void laysOut(ZoneLayoutPage *p, uint32_t zone) {
    if (zone >= p->zoneCount || p->zones[zone][0] < (double)markFrom) return;
    uint32_t display = (uint32_t)(p->zones[zone][1] / (double)markStep);
    if (display >= markLimit) return;
    ZoneCardPage *c = (ZoneCardPage *)((char *)p + 0x4000);
    for (int i = 0; i < cardLimit; i++) c->cards[i].mark = 0;   // the labels are used again, each for any card
    int32_t before = p->laidAt[display];
    p->laidAt[display] = (int32_t)(p->zones[zone][0] * 16);
    if (p->laidAt[display] == before && !c->landed) return;
    c->landed = 0;
    for (int i = 0; i < cardLimit; i++) if (c->cards[i].state) { c->instant = 1; return; }
}

/// Takes the displays the page names out of WindowManager's list of them (a native array of objects, each with its display's number at +0x20), the
/// others kept in their order; with none to keep the list stays as it was. Gives the list.
ZONES void *zoneLeaveOutDisplays(void *list) {
    ZoneLayoutPage *p = page();
    uint32_t count = p->leftOutCount;
    if (!p->on || !count || count > leftOutLimit || ((uintptr_t)list & 0xc000000000000001u)) return list;
    long total = *(long *)((char *)list + 0x10), kept = 0;
    void **displays = (void **)((char *)list + 0x20);
    for (long i = 0; i < total; i++) {
        uint32_t display = *(uint32_t *)((char *)displays[i] + 0x20), k = 0;
        while (k < count && p->leftOut[k] != display) k++;
        if (k == count) displays[kept++] = displays[i];
    }
    if (kept) *(long *)((char *)list + 0x10) = kept;
    return list;
}

/// In place of the call of the layout of grouped windows: it groups by application whatever zone a window is in, so a window's key carries its zone
/// (the zone's number plus one in the empty upper byte of its serial number's empty low half, `zoneTagItemKey`), and each key's zone is noted.
ZONES Layout zoneGroupLayout(char *items, double d0, double d1, double d2, double d3, double d4, double d5) {
    ZoneLayoutPage *p = page();
    long count = *(long *)(items + 0x10);
    p->keyCount = 0;
    if (laidOutByZone(p) && count <= windowLimit) {
        for (long i = 0; i < count; i++) {
            char *item = items + 0x20 + i * 0x50;
            uint64_t app = *(uint64_t *)(item + 8);
            uint32_t tag = !(app & 0xffffff) ? (uint32_t)app >> 24 : 0;
            uint32_t zone = tag && tag <= p->zoneCount ? tag - 1 : zoneOf(p, (const double *)(item + 0x30)), known = p->keyCount, k = 0;
            laysOut(p, zone);
            while (k < known && p->keys[k].used != app) k++;
            if (k == known) {
                p->keys[k].used = app;
                p->keys[k].zone = zone;
                p->keyCount = known + 1;
            }
        }
    }
    return ((GroupLayout *)callable(p->groupLayout))(items, d0, d1, d2, d3, d4, d5);
}

/// The groups of one zone at a time, in that zone: its top 10 down and the same room left under it as the system leaves under a display.
ZONES __attribute__((used)) void zonePackGroups(Rect *rects, uint32_t *sizes, long groups, const char *list, uint64_t below,
                                                double x, double y, double w, double h, double x2, double y2, double w2, double h2, double spacing) {
    ZoneLayoutPage *p = page();
    PackGroups *pack = (PackGroups *)callable(p->packGroups);
    long total = 0;
    for (long g = 0; g < groups && g <= windowLimit; g++) total += sizes[g];
    if (!laidOutByZone(p) || !p->keyCount || groups > windowLimit || total > windowLimit) {
        pack(rects, sizes, groups, x, y, w, h, x2, y2, w2, h2, spacing);
        return;
    }
    union { uint64_t bits; double value; } under = {below};
    double reserve = under.value + 40;
    for (uint32_t zone = 0; zone < p->zoneCount; zone++) {
        Rect area = {p->zones[zone][0], p->zones[zone][1] + 10, p->zones[zone][2], p->zones[zone][3] - 10 - reserve};
        Rect some[windowLimit];
        uint32_t someSizes[windowLimit];
        uint8_t in[windowLimit];
        long n = 0, windows = 0, from = 0;
        for (long g = 0; g < groups; from += sizes[g], g++) {
            uint64_t key = *(const uint64_t *)(list + 0x20 + g * 0x30);
            uint32_t of = 0;
            for (uint32_t k = 0; k < p->keyCount; k++) if (p->keys[k].used == key) { of = p->keys[k].zone; break; }
            in[g] = of == zone;
            if (!in[g] || !sizes[g]) continue;
            for (uint32_t i = 0; i < sizes[g]; i++) {
                const volatile double *r = &rects[from + i].x;
                some[windows + i] = (Rect){r[0], r[1], r[2], r[3]};
            }
            // The first is not a window: the room the group's icon and name take, which stays as it is.
            if (sizes[g] > 1) bringInside(some + windows + 1, sizes[g] - 1, area);
            windows += sizes[g];
            someSizes[n++] = sizes[g];
        }
        if (!n) continue;
        pack(some, someSizes, n, area.x, area.y, area.w, area.h, area.x, area.y, area.w, area.h, spacing);
        from = 0, windows = 0;
        for (long g = 0; g < groups; from += sizes[g], g++) {
            if (!in[g]) continue;
            for (uint32_t i = 0; i < sizes[g]; i++, windows++) {
                volatile double *r = &rects[from + i].x;
                r[0] = some[windows].x, r[1] = some[windows].y, r[2] = some[windows].w, r[3] = some[windows].h;
            }
        }
    }
}

/// The same with grouping off: single windows, whose zones are told by where they stand (`items` of 0x48 from +0x20, the rect at +0x28).
ZONES __attribute__((used)) void zonePackWindows(Rect *rects, long count, const char *items, double x, double y, double w, double h,
                                                 double x2, double y2, double w2, double h2, double spacing,
                                                 double e1, double e2, double e3, double e4) {
    ZoneLayoutPage *p = page();
    PackWindows *pack = (PackWindows *)callable(p->packWindows);
    if (!laidOutByZone(p) || count > windowLimit) {
        pack(rects, count, x, y, w, h, x2, y2, w2, h2, spacing, e1, e2, e3, e4);
        return;
    }
    uint8_t of[windowLimit];
    // The windows' own numbers, written as the items were made (`zoneNumberItem`), give the zone exactly: a window just moved is known where it stood.
    ZoneCardPage *numbers = (ZoneCardPage *)((char *)p + 0x4000);
    for (long i = 0; i < count; i++) {
        uint32_t tag = 0;
        if (numbers->numbered == count) for (uint32_t k = 0; k < p->taggedCount && k < taggedLimit; k++) if (p->tagged[k].window == numbers->number[i]) { tag = p->tagged[k].tag; break; }
        of[i] = (uint8_t)(tag && tag <= p->zoneCount ? tag - 1 : zoneOf(p, (const double *)(items + 0x48 + i * 0x48)));
        laysOut(p, of[i]);
    }
    for (uint32_t zone = 0; zone < p->zoneCount; zone++) {
        Rect area = {p->zones[zone][0], p->zones[zone][1], p->zones[zone][2], p->zones[zone][3]};
        Rect some[windowLimit];
        long n = 0;
        for (long i = 0; i < count; i++) {
            if (of[i] != zone) continue;
            const double *r = (const double *)(items + 0x48 + i * 0x48);
            some[n] = (Rect){r[0], r[1], r[2], r[3]};
            bringInside(some + n++, 1, area);
        }
        if (!n) continue;
        pack(some, n, area.x, area.y, area.w, area.h, area.x, area.y, area.w, area.h, spacing, e1, e2, e3, e4);
        n = 0;
        for (long i = 0; i < count; i++) {
            if (of[i] != zone) continue;
            volatile double *r = &rects[i].x;
            r[0] = some[n].x, r[1] = some[n].y, r[2] = some[n].w, r[3] = some[n].h, n++;
        }
    }
}

// The layout's Mission Control scrolls by drawing its cards moved: every card goes through one call of WindowManager's, which `zoneCardTransform`
// stands in front of, so nothing else draws a card the app holds.
typedef void SetTransform(void *, uint32_t, const double *);
typedef void *CreateTransaction(int);
typedef void CommitTransaction(void *, int);
typedef void ReleaseObject(void *);
typedef int ConnectionID(void);
typedef int64_t EventField(void *, uint32_t);

INLINE ZoneCardPage *cardPage(void) { return (ZoneCardPage *)((char *)page() + 0x4000); }

INLINE void copyMatrix(double *to, const double *from) { for (int i = 0; i < 16; i++) ((volatile double *)to)[i] = from[i]; }

/// Far to the left of every display.
INLINE void hide(ZoneCard *card) { card->matrix[12] = card->matrix[0] * 100000; }

ZONES void zoneCardTransform(void *transaction, uint32_t window, const double *matrix) {
    ZoneCardPage *p = cardPage();
    SetTransform *set = (SetTransform *)callable(p->set);
    ZoneCard *card = 0;
    for (int i = 0; i < cardLimit; i++) if (p->cards[i].window == window) { card = &p->cards[i]; break; }
    if (!card) {
        for (int i = 0; i < cardLimit; i++) {   // the one of WindowManager's own drawn longest ago goes
            ZoneCard *c = &p->cards[i];
            if (!c->state && (!card || c->stamp < card->stamp)) card = c;
        }
        if (!card) { set(transaction, window, matrix); return; }
        card->window = window;
        card->frame = card->mark = 0;
        // A window first drawn while its display scrolls is a frame WindowManager has just made round a card, which may begin left of the display.
        double x = -matrix[12] / matrix[0], y = -matrix[13] / matrix[0];
        int left = (int16_t)(p->from >> 16), right = (int16_t)(p->to >> 16);
        if (p->moving && x >= 2 * left - right && x < right && y >= (int16_t)p->from && y < (int16_t)p->to)
            card->state = 1, card->frame = 1, card->calls = 0;
    }
    card->stamp = ++p->draws;
    card->scale = matrix[0], card->x = matrix[12], card->y = matrix[13];
    // A mark of a display, or its icon and name: never seen, also not on its way back across the displays when Mission Control closes.
    if (!card->state && (card->mark || -matrix[12] / matrix[0] > (double)markFrom)) {
        card->mark = 1;
        copyMatrix(card->matrix, matrix);
        hide(card);
        set(transaction, window, card->matrix);
        return;
    }
    if (card->frame && card->state && ++card->calls <= 240) {   // round a card laid out where it does not stand yet: shown once the cards rest
        copyMatrix(card->matrix, matrix);
        hide(card);
        set(transaction, window, card->matrix);
        return;
    }
    // A far change of size or height is Mission Control closing: let go then, and of one not moved for long.
    double scale = card->matrix[0], size = __builtin_fabs(matrix[0] - scale), level = 0;
    if (card->state) level = __builtin_fabs(matrix[13] / matrix[0] - card->matrix[13] / scale);   // points of the screen
    if (card->state && (size > 0.15 * scale || level > 60)) card->state = 0, p->landed = 0, p->instant = 0, p->moving = 0;
    if (card->state && ++card->calls > 240) card->state = 0;
    if (card->state == 2 && !p->landed && !p->instant) card->state = 3;
    if (!card->state) copyMatrix(card->matrix, matrix);
    set(transaction, window, card->matrix);
}

ZONES void zoneCardCommand(void *event) {
    ZoneCardPage *p = cardPage();
    uint64_t data = (uint64_t)((EventField *)callable(p->field))(event, 42);   // kCGEventSourceUserData
    if (data >> 48 != cardCommandMark) return;
    uint32_t command = (data >> 32) & 0xffff, value = (uint32_t)data;
    if (command == cardFrom) p->from = value;
    if (command == cardTo) p->to = value, p->moving = 1;
    if (command == cardDrop) p->moving = p->landed = 0;
    void *transaction = 0;
    for (int i = 0; i < cardLimit; i++) {
        ZoneCard *card = &p->cards[i];
        if (!card->window) continue;
        int redraw = 0;
        if (command == cardTakeFrame && card->window == value && !card->state) {
            card->state = 1, card->frame = 1, card->calls = 0;
            hide(card);
            redraw = 1;
        } else if (command == cardTake && card->window == value && card->state != 1) {
            // One still held from the scroll before goes on from where it was first taken.
            if (!card->state) card->frame = 0, card->from = card->matrix[12];
            card->state = 1, card->calls = 0, p->instant = 0;
        } else if (command == cardMove && card->state) {   // the value: how far right of where it was taken, in sixteenths of a point
            card->calls = 0;
            if (card->frame) continue;
            card->matrix[12] = card->from - card->matrix[0] * ((int32_t)value / 16.0);
            redraw = 1;
        } else if (command == cardLand && card->state) {
            card->state = card->frame ? 1 : 2, card->calls = 0, p->landed = 1;
        } else if (command == cardDrop) {
            // To where WindowManager drew it last, if that is the new layout (or it is a frame); else its next draw is its own.
            if (card->state == 3 || (card->frame && card->state)) card->matrix[0] = card->matrix[5] = card->scale, card->matrix[12] = card->x, card->matrix[13] = card->y, redraw = 1;
            card->state = 0;
        }
        if (!redraw) continue;
        if (!transaction) transaction = ((CreateTransaction *)callable(p->create))(((ConnectionID *)callable(p->connection))());
        if (transaction) ((SetTransform *)callable(p->set))(transaction, card->window, card->matrix);
    }
    if (!transaction) return;
    ((CommitTransaction *)callable(p->commit))(transaction, 0);
    ((ReleaseObject *)callable(p->release))(transaction);
}

// In place of `fsub d8, d0, d1` (the seconds since the animator's last frame): the layout a scroll ends with is given three seconds at once, so its
// springs are at their ends in that frame and nothing travels on screen. `instant` is 56 bytes into the card page (two pages after the code's).
__asm__(".section __TEXT,__zones,regular,pure_instructions\n"
        ".p2align 2\n"
        ".globl _zoneAnimatorStep\n_zoneAnimatorStep:\n fsub d8, d0, d1\n adr x16, .\n and x16, x16, #0xffffffffffffc000\n add x16, x16, #8, lsl #12\n"
        " ldr w17, [x16, #56]\n cbz w17, 1f\n str wzr, [x16, #56]\n fmov d8, #3.0\n"
        "1: ret\n"
        ".text\n");
_Static_assert(__builtin_offsetof(ZoneCardPage, instant) == 56, "the code's assembly");

// The event (x19) is looked at for a command, then the cards' route goes on (`cardRouteCode`, 0x7c0 into the code page).
__asm__(".section __TEXT,__zones,regular,pure_instructions\n"
        ".p2align 2\n"
        ".globl _zoneRouteEntry\n_zoneRouteEntry:\n stp x29, x30, [sp, #-16]!\n mov x29, sp\n mov x0, x19\n bl _zoneCardCommand\n ldp x29, x30, [sp], #16\n"
        " adr x16, .\n and x16, x16, #0xffffffffffffc000\n add x16, x16, #0x7c0\n br x16\n"
        ".text\n");

// What the two packers' callers hold in registers, handed on as arguments (the stack stays as it is): the groups (x22) and the room under the
// display less 40 ([sp, #0x10]); the windows (x19).
__asm__(".section __TEXT,__zones,regular,pure_instructions\n"
        ".p2align 2\n"
        ".globl _zoneGroupsEntry\n_zoneGroupsEntry:\n mov x3, x22\n ldr x4, [sp, #0x10]\n b _zonePackGroups\n"
        ".globl _zoneWindowsEntry\n_zoneWindowsEntry:\n mov x2, x19\n b _zonePackWindows\n"
        ".text\n");

// The icon and name of a second zone's card. WindowManager makes them per application (by serial number): where it reads a window's serial number
// to group by it, a window listed as tagged gives the tagged one (as above); where it then looks the application itself up, the tag is taken off.
// `zonetag`: the tag of the window number in w17, left in w17 (0 outside the layout's Mission Control); x16 is used, x9 and x10 kept.
__asm__(".section __TEXT,__zones,regular,pure_instructions\n"
        ".p2align 2\n"
        ".macro zonetag\n"
        " stp x9, x10, [sp, #-16]!\n"
        " adr x16, .\n and x16, x16, #0xffffffffffffc000\n add x16, x16, #0x4000\n"
        " ldr w9, [x16]\n cbz w9, 2f\n"
        " mov x9, #0x2000\n ldr w9, [x16, x9]\n cbz w9, 2f\n"
        " add x16, x16, #3, lsl #12\n add x16, x16, #0xa48\n"
        " ldr w9, [x16], #8\n cmp w9, #128\n b.hi 2f\n"
        "1: cbz w9, 2f\n ldr w10, [x16]\n cmp w10, w17\n b.eq 3f\n add x16, x16, #8\n sub w9, w9, #1\n b 1b\n"
        "3: ldr w17, [x16, #4]\n b 4f\n"
        "2: mov w17, #0\n"
        "4: ldp x9, x10, [sp], #16\n"
        ".endm\n"
        // In place of `ldr d0, [x8, #0x10]` (a grouped item's key, from which `zoneGroupLayout` reads its zone); x24 is the window's record.
        // In place of `ldr d0, [sp, #0xc0]` after the making of a single window's item (x28 its place, x24 the count with it): the window's record is
        // in the copy at [sp, #0x168], its number at +0x84, noted in the card page (+0x48 the count, then the numbers).
        ".globl _zoneNumberItem\n_zoneNumberItem:\n ldr d0, [sp, #0xc0]\n ldr x16, [sp, #0x168]\n ldr w16, [x16, #0x84]\n"
        " adr x17, .\n and x17, x17, #0xffffffffffffc000\n add x17, x17, #8, lsl #12\n add x17, x17, #0x48\n"
        " cmp x28, #128\n b.hs 1f\n str w24, [x17]\n add x17, x17, x28, lsl #2\n str w16, [x17, #4]\n1: ret\n"
        ".globl _zoneTagItemKey\n_zoneTagItemKey:\n ldr d0, [x8, #0x10]\n ldr w17, [x24, #0x84]\n zonetag\n"
        " cbz w17, 9f\n fmov x16, d0\n cbnz w16, 9f\n orr x16, x16, x17, lsl #24\n fmov d0, x16\n9: ret\n"
        // In place of `ldp w22, w24, [x8, #0x10]` (the application keys). The window's record (its number at +0x84)
        // is the x9'th word of the table at [x19 + 0x38].
        ".globl _zoneTagAppKey\n_zoneTagAppKey:\n ldp w22, w24, [x8, #0x10]\n ldr x17, [x19, #0x38]\n ldr x17, [x17, x9, lsl #3]\n ldr w17, [x17, #0x84]\n zonetag\n"
        " cbz w17, 5f\n cbnz w22, 5f\n lsl w22, w17, #24\n5: ret\n"
        // In place of `ldr x21, [x8, #0x10]` (the windows by display and application, d8 the same); x0 is the window's record.
        ".globl _zoneTagViewKey\n_zoneTagViewKey:\n ldr x21, [x8, #0x10]\n ldr w17, [x0, #0x84]\n zonetag\n"
        " cbz w17, 6f\n cbnz w21, 6f\n lsl w17, w17, #24\n orr x21, x21, x17\n fmov d8, x21\n6: ret\n"
        // In place of a call that follows the serial number's load into w20; the record is at [sp, #0x90].
        ".globl _zoneTagWindowKey\n_zoneTagWindowKey:\n ldr x17, [sp, #0x90]\n0: ldr w17, [x17, #0x84]\n zonetag\n"
        " cbz w17, 7f\n cbnz w20, 7f\n lsl w20, w17, #24\n"
        "7: adr x16, .\n and x16, x16, #0xffffffffffffc000\n add x16, x16, #0x7, lsl #12\n ldr x16, [x16, #0xa38]\n br x16\n"
        // In place of the two lookups of an application by its serial number (x0): the system's, with the tag off.
        ".globl _zoneUntagIcon\n_zoneUntagIcon:\n"
        ".globl _zoneUntagName\n_zoneUntagName:\n"
        " tst w0, #0xffffff\n b.ne 8f\n lsr x17, x0, #32\n cbz x17, 8f\n and x0, x0, #0xffffffff00000000\n"
        "8: adr x16, .\n and x16, x16, #0xffffffffffffc000\n add x16, x16, #0x7, lsl #12\n ldr x16, [x16, #0xa40]\n br x16\n"
        // The groups' packer in macOS 27.2 and 27.0: the groups in x23, the room at [sp, #0x40].
        ".globl _zoneGroupsEntry27_2\n_zoneGroupsEntry27_2:\n mov x3, x23\n ldr x4, [sp, #0x40]\n b _zonePackGroups\n"
        // The same reads in macOS 27.0. A single window's item: in place of the call of the code that copies its record (word x24 * x26 from x25; x27 its
        // place, the count with it one more), gone on to from here.
        ".globl _zoneNumberItem27_0\n_zoneNumberItem27_0:\n madd x16, x24, x26, x25\n ldr x16, [x16]\n ldr w16, [x16, #0x84]\n"
        " adr x17, .\n and x17, x17, #0xffffffffffffc000\n add x17, x17, #8, lsl #12\n add x17, x17, #0x48\n"
        " cmp x27, #128\n b.hs 1f\n add x17, x17, x27, lsl #2\n str w16, [x17, #4]\n sub x17, x17, x27, lsl #2\n add w16, w27, #1\n str w16, [x17]\n"
        "1: adr x16, .\n and x16, x16, #0xffffffffffffc000\n add x16, x16, #0x7, lsl #12\n ldr x16, [x16, #0xe90]\n br x16\n"
        // A grouped item's key: `ldr d12, [x11, #0x10]`, the record in x10.
        ".globl _zoneTagItemKey27_0\n_zoneTagItemKey27_0:\n ldr d12, [x11, #0x10]\n ldr w17, [x10, #0x84]\n zonetag\n"
        " cbz w17, 9f\n fmov x16, d12\n cbnz w16, 9f\n orr x16, x16, x17, lsl #24\n fmov d12, x16\n9: ret\n"
        // The application keys: `ldp w28, w23, [x8, #0x10]`, x9 the record's place in the table in bytes.
        ".globl _zoneTagAppKey27_0\n_zoneTagAppKey27_0:\n ldp w28, w23, [x8, #0x10]\n ldr x17, [x19, #0x38]\n ldr x17, [x17, x9]\n ldr w17, [x17, #0x84]\n zonetag\n"
        " cbz w17, 5f\n cbnz w28, 5f\n lsl w28, w17, #24\n5: ret\n"
        // The windows by display and application: `ldr x20, [x8, #0x10]`, the record in x27.
        ".globl _zoneTagViewKey27_0\n_zoneTagViewKey27_0:\n ldr x20, [x8, #0x10]\n ldr w17, [x27, #0x84]\n zonetag\n"
        " cbz w17, 6f\n cbnz w20, 6f\n lsl w17, w17, #24\n orr x20, x20, x17\n fmov d8, x20\n6: ret\n"
        // The call after the load into w20: the record at [sp, #0x190].
        ".globl _zoneTagWindowKey27_0\n_zoneTagWindowKey27_0:\n ldr x17, [sp, #0x190]\n b 0b\n"
        ".text\n");
