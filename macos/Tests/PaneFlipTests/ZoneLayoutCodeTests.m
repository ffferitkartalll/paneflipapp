#import <XCTest/XCTest.h>
#import <mach-o/dyld.h>
#import <mach-o/getsect.h>
#import <sys/mman.h>
#import <dlfcn.h>
#import <ptrauth.h>
#include "ZoneLayoutCode.h"

typedef struct { double x, y, w, h; } Box;
void zonePackGroups(Box *, uint32_t *, long, const char *, uint64_t, double, double, double, double, double, double, double, double, double);
void zonePackWindows(Box *, long, const char *, double, double, double, double, double, double, double, double, double, double, double, double, double);

static int packs;
static Box firstRoom, firstWindow;
// Stand-ins for the system's packers: each lays what it gets in a row at the top left of its area.
static void packGroups(Box *r, uint32_t *sizes, long groups, double x, double y, double w, double h, double x2, double y2, double w2, double h2, double spacing) {
    if (!packs++) { firstRoom = r[0]; firstWindow = r[1]; }
    long at = 0;
    for (long g = 0; g < groups; g++) for (uint32_t i = 0; i < sizes[g]; i++, at++) r[at] = (Box){x + g * 10, y, w, h};
}
static void packWindows(Box *r, long n, double x, double y, double w, double h, double x2, double y2, double w2, double h2, double spacing, double a, double b, double c, double d) {
    packs++;
    for (long i = 0; i < n; i++) r[i] = (Box){x + i * 10, y, w, h};
}
static Layout groupLayout(char *items, double a, double b, double c, double d, double e, double f) { return (Layout){items, NULL}; }

static uint64_t same(uint64_t app) { return app; }

// Stand-ins for the calls that draw a card: the last translation drawn, and how often a transaction was committed.
static double drawn;
static int commits;
static uint64_t posted;
static void setTransform(void *transaction, uint32_t window, const double *matrix) { drawn = matrix[12]; }
static void *createTransaction(int connection) { return &commits; }
static void commitTransaction(void *transaction, int sync) { commits++; }
static void releaseObject(void *object) {}
static int connectionID(void) { return 1; }
static int64_t eventField(void *event, uint32_t field) { return (int64_t)posted; }

/// The code runs from a copy of its section, as it does in WindowManager: a reference out of the section would crash here.
@interface ZoneLayoutCodeTests : XCTestCase
@end

@implementation ZoneLayoutCodeTests {
    uint8_t *code;
    ZoneLayoutPage *page;
    const uint8_t *section;
}

- (void)setUp {
    Dl_info info;
    dladdr((void *)zonePackWindows, &info);
    unsigned long size = 0;
    section = getsectiondata(info.dli_fbase, "__TEXT", "__zones", &size);
    code = mmap(NULL, 0xc000, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    memcpy(code + 0x1000, section, size);
    XCTAssertEqual(mprotect(code, 0x4000, PROT_READ | PROT_EXEC), 0);
    page = (ZoneLayoutPage *)(code + 0x4000);
    page->on = 1;
    page->zoneCount = 2;
    memcpy(page->zones, (double[2][4]){{0, 0, 500, 900}, {500, 0, 500, 900}}, sizeof(double[2][4]));
    const float windows[3][4] = {{0, 0, 500, 900}, {500, 0, 500, 900}, {-400, 0, 480, 900}};   // the third waits off the screen, in zone 1
    const uint32_t zones[3] = {0, 1, 1};
    for (int i = 0; i < 3; i++) {
        memcpy(&page->windows[i], windows[i], sizeof(windows[i]));
        page->windows[i].zone = zones[i];
    }
    page->windowCount = 3;
    page->packGroups = (uint64_t)packGroups;
    page->packWindows = (uint64_t)packWindows;
    page->groupLayout = (uint64_t)groupLayout;
    packs = 0;
}

- (void)tearDown { munmap(code, 0xc000); }

/// Three and four displays, which no Mac here can show: those named leave the list, the others stay in order.
- (void)testTheDisplaysNamedLeaveTheList {
    void *(*filter)(void *) = (void *(*)(void *))(code + 0x1000 + ((uintptr_t)ptrauth_strip((void *)zoneLeaveOutDisplays, ptrauth_key_function_pointer) - (uintptr_t)section));
    filter = ptrauth_sign_unauthenticated((void *)filter, ptrauth_key_function_pointer, 0);
    struct { char header[0x20]; uint32_t id; } displays[4];
    struct { char header[0x10]; long count; char pad[8]; void *values[4]; } list;
    for (int i = 0; i < 4; i++) displays[i].id = 10 + i;
    for (int i = 0; i < 4; i++) list.values[i] = &displays[i];
    list.count = 4;
    page->leftOutCount = 2; page->leftOut[0] = 10; page->leftOut[1] = 12;
    filter(&list);
    XCTAssertEqual(list.count, 2);
    XCTAssertEqual(list.values[0], (void *)&displays[1]);
    XCTAssertEqual(list.values[1], (void *)&displays[3]);
    page->leftOut[0] = 11; page->leftOut[1] = 13;
    filter(&list);
    XCTAssertEqual(list.count, 2, @"none would stay: as it was");
    page->leftOutCount = 0;
    filter(&list);
    XCTAssertEqual(list.count, 2);
}

- (void *)copied:(void *)function { return code + 0x1000 + ((const uint8_t *)function - section); }

- (void)testSingleWindowsArePackedInTheirOwnZones {
    static char items[0x20 + 3 * 0x48];
    Box stands[3] = {{500, 0, 500, 900}, {0, 0, 500, 900}, {-400, 0, 480, 900}}, rects[3] = {0};
    for (int i = 0; i < 3; i++) memcpy(items + 0x48 + i * 0x48, &stands[i], sizeof(Box));
    ((typeof(&zonePackWindows))[self copied:zonePackWindows])(rects, 3, items, 0, 0, 1000, 900, 0, 0, 1000, 900, 8, 0, 0, 0, 0);
    XCTAssertEqual(packs, 2);
    XCTAssertEqual(rects[1].x, 0);
    XCTAssertEqual(rects[0].x, 500);
    XCTAssertEqual(rects[2].x, 510);
}

- (void)testAnApplicationInTwoZonesIsGroupedOncePerZone {
    static char items[0x20 + 3 * 0x50], list[0x20 + 2 * 0x30];
    *(long *)(items + 0x10) = 3;
    // where they stood before a scroll moved them: nothing of their zones is read from it
    Box stands[3] = {{500, 0, 500, 900}, {0, 0, 500, 900}, {-400, 0, 480, 900}};
    const uint64_t app = 7ull << 32;
    for (int i = 0; i < 3; i++) {
        *(uint64_t *)(items + 0x20 + i * 0x50 + 8) = app | (i ? 2u : 1u) << 24;
        memcpy(items + 0x20 + i * 0x50 + 0x30, &stands[i], sizeof(Box));
    }
    ((typeof(&zoneGroupLayout))[self copied:zoneGroupLayout])(items, 0, 0, 0, 0, 0, 0);
    uint64_t keys[3];
    for (int i = 0; i < 3; i++) keys[i] = *(uint64_t *)(items + 0x20 + i * 0x50 + 8);
    XCTAssertNotEqual(keys[1], keys[0]);
    XCTAssertEqual(keys[2], keys[1]);
    XCTAssertEqual(page->matched, 0);

    // the second zone's group is listed first: each is packed in its own zone, 10 down and with the room under it left
    *(uint64_t *)(list + 0x20) = keys[1];
    *(uint64_t *)(list + 0x50) = keys[0];
    // each group starts with the room for its icon and name, then its windows
    uint32_t sizes[2] = {3, 2};
    const Box room = {0, 0, 128, 40};
    Box rects[5] = {room, stands[1], stands[2], room, stands[0]};
    union { double value; uint64_t bits; } under = {-40 + 60};
    ((typeof(&zonePackGroups))[self copied:zonePackGroups])(rects, sizes, 2, list, under.bits, 0, 10, 1000, 830, 0, 10, 1000, 830, 20);
    XCTAssertEqual(packs, 2);
    XCTAssertEqual(firstRoom.x, 0);   // zone 0's group is packed first: its room untouched
    XCTAssertEqual(firstWindow.y, -25);   // taller than its area: centred in it
    XCTAssertEqual(rects[2].x, 500);
    XCTAssertEqual(rects[4].x, 0);
    XCTAssertEqual(rects[4].y, 10);
    XCTAssertEqual(rects[4].h, 830);
}

/// WindowManager's own registers and stack as they are at the call: the list and the room under the display less 40 are not where they were in the build before.
- (void)testTheRoomUnderAZoneIsReadWhereEachBuildHoldsIt {
    static char list[0x20 + 0x30];
    *(uint64_t *)(list + 0x20) = 7;
    page->keys[0].used = 7;
    page->keyCount = 1;
    for (int build = 0; build < 2; build++) {   // 27.3, then 27.2 and 27.0
        uint32_t sizes[1] = {2};
        Box rects[2] = {{0, 0, 128, 40}, {0, 0, 500, 900}};
        register void *entry __asm__("x11") = [self copied:build ? zoneGroupsEntry27_2 : zoneGroupsEntry];
        register void *listAt __asm__("x12") = list;
        register Box *rectsAt __asm__("x0") = rects;
        register uint32_t *sizesAt __asm__("x1") = sizes;
        register long groups __asm__("x2") = 1;
        register double room __asm__("d16") = 60 - 40, other __asm__("d17") = 500;
        register uint64_t old __asm__("x13") = build;
        __asm__ volatile("sub sp, sp, #0x60\n stp x22, x23, [sp, #0x50]\n fmov d18, #20.0\n str d18, [sp]\n"
                         " cbnz x13, 1f\n mov x22, x12\n mov x23, #0\n str d16, [sp, #0x10]\n str d17, [sp, #0x40]\n b 2f\n"
                         "1: mov x23, x12\n mov x22, #0\n str d17, [sp, #0x10]\n str d16, [sp, #0x40]\n"
                         "2: blr x11\n ldp x22, x23, [sp, #0x50]\n add sp, sp, #0x60"
                         : "+r"(rectsAt), "+r"(sizesAt), "+r"(groups), "+r"(entry), "+r"(listAt), "+r"(old), "+w"(room), "+w"(other)
                         : : "x3", "x4", "x5", "x6", "x7", "x8", "x9", "x10", "x14", "x15", "x16", "x17", "x30", "d0", "d1", "d2", "d3", "d4", "d5", "d6", "d7",
                             "d18", "d19", "d20", "d21", "d22", "d23", "d24", "d25", "d26", "d27", "d28", "d29", "d30", "d31", "cc", "memory");
        XCTAssertEqual(rects[1].y, 10);
        XCTAssertEqual(rects[1].h, 830, @"10 above and 60 under it");
    }
}

- (void)testATaggedWindowIsReadWithItsZonesTagAndLookedUpWithout {
    page->taggedCount = 1;
    page->tagged[0].window = 42;
    page->tagged[0].tag = 2;
    page->appFind = (uint64_t)same;
    const uint64_t app = 7ull << 32;
    uint32_t record[0x88 / 4] = {0}, application[6] = {0, 0, 0, 0, 0, 7};
    record[0x84 / 4] = 42;
    void *records[1] = {record}, *table[8] = {0};
    table[0x38 / 8] = records;
    uint64_t low = 0, high = 0;
    register void *entry __asm__("x11") = [self copied:zoneTagAppKey];
    register void *applicationAt __asm__("x8") = application;
    register void *tableAt __asm__("x12") = table;
    __asm__ volatile("stp x22, x24, [sp, #-32]!\n str x19, [sp, #16]\n mov x19, x12\n mov x9, #0\n blr x11\n mov %0, x22\n mov %1, x24\n ldr x19, [sp, #16]\n ldp x22, x24, [sp], #32"
                     : "=r"(low), "=r"(high) : "r"(entry), "r"(applicationAt), "r"(tableAt) : "x9", "x16", "x17", "x30", "cc", "memory");
    XCTAssertEqual(low, 2u << 24);
    XCTAssertEqual(high, 7u);
    typedef uint64_t Find(uint64_t);
    XCTAssertEqual(((Find *)[self copied:zoneUntagIcon])(app | 2u << 24), app);
    XCTAssertEqual(((Find *)[self copied:zoneUntagName])(app), app);
}

- (void)testALayoutOfADisplayIsNotedByItsMark {
    ZoneCardPage *cards = (ZoneCardPage *)(code + 0x8000);
    memcpy(page->zones, (double[3][4]){{0, 0, 500, 900}, {100000, 0, 1000, 1000}, {98900, 2000, 1000, 1000}}, sizeof(double[3][4]));
    page->zoneCount = 3;
    page->laidAt[0] = 100500 * 16;   // the first display's scroll is not this layout's
    page->laidAt[1] = 99000 * 16;
    page->taggedCount = 1;
    page->tagged[0].window = 11; page->tagged[0].tag = 3;
    cards->numbered = 1; cards->number[0] = 11;
    static char items[0x20 + 0x48];
    Box laid[1] = {0};
    ((typeof(&zonePackWindows))[self copied:zonePackWindows])(laid, 1, items, 0, 0, 1000, 900, 0, 0, 1000, 900, 8, 0, 0, 0, 0);
    XCTAssertEqual(page->laidAt[1], 98900 * 16, "the payload asks again while this is not where the mark is");
    XCTAssertEqual(page->laidAt[0], 100500 * 16);
}

- (void)testSingleWindowsAreToldByTheirNumbersWhateverPlaceWindowManagerHoldsThemAt {
    ZoneCardPage *cards = (ZoneCardPage *)(code + 0x8000);
    page->taggedCount = 2;
    page->tagged[0].window = 11; page->tagged[0].tag = 2;
    page->tagged[1].window = 12; page->tagged[1].tag = 1;
    cards->numbered = 2; cards->number[0] = 11; cards->number[1] = 12;
    static char items[0x20 + 2 * 0x48];
    Box stale[2] = {{-5000, 0, 500, 900}, {-5000, 0, 500, 900}}, rects[2] = {0};   // both held where they stood long ago
    for (int i = 0; i < 2; i++) memcpy(items + 0x48 + i * 0x48, &stale[i], sizeof(Box));
    ((typeof(&zonePackWindows))[self copied:zonePackWindows])(rects, 2, items, 0, 0, 1000, 900, 0, 0, 1000, 900, 8, 0, 0, 0, 0);
    XCTAssertEqual(rects[0].x, 500, "window 11 is in the second zone");
    XCTAssertEqual(rects[1].x, 0, "window 12 in the first");
    cards->numbered = 3;   // not these items' numbers: by place as before
    ((typeof(&zonePackWindows))[self copied:zonePackWindows])(rects, 2, items, 0, 0, 1000, 900, 0, 0, 1000, 900, 8, 0, 0, 0, 0);
}

- (void)testAGroupedItemsKeyCarriesItsWindowsZone {
    page->taggedCount = 1;
    page->tagged[0].window = 42;
    page->tagged[0].tag = 2;
    uint32_t record[0x88 / 4] = {0}, application[6] = {0, 0, 0, 0, 0, 7};
    record[0x84 / 4] = 42;
    for (int listed = 1; listed >= 0; listed--) {
        record[0x84 / 4] = listed ? 42 : 43;
        register void *entry __asm__("x11") = [self copied:zoneTagItemKey];
        register void *applicationAt __asm__("x8") = application;
        register void *recordAt __asm__("x12") = record;
        uint64_t key = 0;
        __asm__ volatile("str x24, [sp, #-16]!\n mov x24, x12\n blr x11\n fmov %0, d0\n ldr x24, [sp], #16"
                         : "=r"(key) : "r"(entry), "r"(applicationAt), "r"(recordAt) : "d0", "x16", "x17", "x30", "cc", "memory");
        XCTAssertEqual(key, 7ull << 32 | (listed ? 2u << 24 : 0));
    }
}

- (void)testWithNoZonesListedTheSystemPacksAsItDoes {
    page->zoneCount = 0;
    Box rects[2] = {0};
    ((typeof(&zonePackWindows))[self copied:zonePackWindows])(rects, 2, NULL, 3, 0, 1000, 900, 3, 0, 1000, 900, 8, 0, 0, 0, 0);
    XCTAssertEqual(packs, 1);
    XCTAssertEqual(rects[1].x, 13);
}


- (void)testAScrolledCardIsDrawnWhereTheAppLeftItUntilItIsLetGo {
    ZoneCardPage *cards = (ZoneCardPage *)(code + 0x8000);
    cards->set = (uint64_t)setTransform; cards->create = (uint64_t)createTransaction; cards->commit = (uint64_t)commitTransaction;
    cards->release = (uint64_t)releaseObject; cards->connection = (uint64_t)connectionID; cards->field = (uint64_t)eventField;
    void (*draw)(void *, uint32_t, const double *) = (void *)(code + 0x1000 + ((const uint8_t *)zoneCardTransform - section));
    void (*command)(void *) = (void *)(code + 0x1000 + ((const uint8_t *)zoneCardCommand - section));
    void (^send)(uint32_t, int32_t) = ^(uint32_t kind, int32_t value) {
        posted = (uint64_t)cardCommandMark << 48 | (uint64_t)kind << 32 | (uint32_t)value;
        command(NULL);
    };
    double matrix[16] = {2, 0, 0, 0, 0, 2, 0, 0, 0, 0, 1, 0, -200, 0, 0, 1};   // a half size card at x 100
    draw(NULL, 7, matrix);
    send(cardTake, 7);
    send(cardMove, 50 * 16);
    XCTAssertEqual(drawn, -300, "drawn at 150");
    XCTAssertEqual(commits, 1);
    draw(NULL, 7, matrix);
    XCTAssertEqual(drawn, -300, "WindowManager's own draw does not move it back");
    send(cardLand, 0);
    Box rects[1] = {0};
    static char mark[0x20 + 0x48];
    page->zoneCount = 1;
    page->zones[0][0] = 100000; page->zones[0][1] = 0;
    page->laidAt[0] = 100000 * 16;   // a scroll that ends where it began
    ((typeof(&zonePackWindows))[self copied:zonePackWindows])(rects, 1, mark, 0, 0, 1000, 900, 0, 0, 1000, 900, 8, 0, 0, 0, 0);
    XCTAssertEqual(cards->instant, 1, "the layout a scroll ends with finishes in one frame");
    matrix[12] = -200;
    draw(NULL, 7, matrix);
    XCTAssertEqual(drawn, -300, "not yet at its end");
    // the animator's frame time: three seconds once, then its own
    double (*step)(void) = (void *)[self copied:zoneAnimatorStep];
    for (int i = 0; i < 2; i++) {
        register void *entry __asm__("x11") = (void *)step;
        double seconds;
        __asm__ volatile("str d8, [sp, #-16]!\n fmov d0, #1.0\n fmov d1, #0.5\n blr x11\n fmov %d0, d8\n ldr d8, [sp], #16"
                         : "=w"(seconds) : "r"(entry) : "d0", "d1", "x16", "x17", "x30", "cc", "memory");
        XCTAssertEqual(seconds, i ? 0.5 : 3.0);
    }
    matrix[12] = -420;
    draw(NULL, 7, matrix);
    XCTAssertEqual(drawn, -300, "laid out at its end, still drawn on its way");
    send(cardMove, 60 * 16);
    XCTAssertEqual(drawn, -320);
    send(cardDrop, 0);
    XCTAssertEqual(drawn, -420, "let go: where WindowManager has it");
    send(cardTake, 7);
    send(cardMove, 16);
    matrix[0] = matrix[5] = 1;
    draw(NULL, 7, matrix);
    XCTAssertEqual(drawn, -420, "another size (Mission Control closes): let go at once");
    send(cardTake, 7);
    send(cardMove, 16);
    matrix[0] = matrix[5] = 2; matrix[12] = -200; matrix[13] = -2000;   // low on the screen, at y 1000
    draw(NULL, 7, matrix);
    send(cardTake, 7);
    send(cardMove, 16);
    send(cardLand, 0);
    matrix[0] = matrix[5] = 1.9; matrix[12] = -240; matrix[13] = -1873;   // 5% larger, 14 points higher
    draw(NULL, 7, matrix);
    XCTAssertEqual(drawn, -202, "the relayout's own swelling: held");
    send(cardTake, 7);
    send(cardMove, 16);
    matrix[0] = matrix[5] = 2; matrix[12] = -500; matrix[13] = -1600;
    draw(NULL, 7, matrix);
    XCTAssertEqual(drawn, -500, "another height (a full size card on its way home): let go at once");
    send(cardDrop, 0);
    matrix[0] = matrix[5] = 2; matrix[12] = -200; matrix[13] = 0;   // the system's frame, at x 100
    draw(NULL, 9, matrix);
    send(cardTake, 7);
    send(cardTakeFrame, 9);
    XCTAssertEqual(drawn, 200000, "out of sight while the cards move");
    send(cardLand, 50 * 16);
    matrix[0] = matrix[5] = 1; matrix[12] = -500;   // round another, smaller card, where it will come to rest
    draw(NULL, 9, matrix);
    XCTAssertEqual(drawn, 100000, "that card does not stand there yet");
    send(cardDrop, 0);
    send(cardTake, 7);
    send(cardFrom, 0);
    send(cardTo, 1000 << 16 | 1000);
    matrix[0] = matrix[5] = 1; matrix[12] = 400; matrix[13] = -100;
    draw(NULL, 10, matrix);
    XCTAssertEqual(drawn, 100000, "also one that begins left of the display");
    matrix[12] = -300;
    draw(NULL, 11, matrix);
    XCTAssertEqual(drawn, 100000, "a frame made during the scroll waits too");
    send(cardDrop, 0);
    XCTAssertEqual(drawn, -300, "there once the cards rest");
    matrix[12] = -60000;   // the label of a display's mark
    draw(NULL, 13, matrix);
    matrix[12] = -300;
    draw(NULL, 13, matrix);
    XCTAssertEqual(drawn, 100000, "Mission Control closes: the mark's label is not seen crossing the display");
    send(cardLand, 0);   // nothing is held: the next layout (a new Mission Control) animates as ever
    page->zoneCount = 0;
    Box one[1] = {0};
    ((typeof(&zonePackWindows))[self copied:zonePackWindows])(one, 1, NULL, 0, 0, 1000, 900, 0, 0, 1000, 900, 8, 0, 0, 0, 0);
    XCTAssertEqual(cards->instant, 0);
}

@end
