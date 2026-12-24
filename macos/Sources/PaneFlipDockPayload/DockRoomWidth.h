/// How wide an empty zone's room for a dragged icon is, in tiles. The room is the place the icon drops into: what stands in its zone (the place the Dock opens under the dragged icon, then the dropped icon)
/// takes its width from it, so the zone stays one icon wide. `kinds`: the bar's tiles in order, 'h' a head (the bar's end tile counts as one), 'r' a room, 'd' the place the Dock opens, 't' any other tile; before the first head that place is the first zone's (as `zoneAt` has it); `widths`: theirs now, in tiles.
static inline float DockRoomWidth(const char *kinds, const float *widths, int count, int room) {
    float taken = 0;
    int i = room - 1, head = -1;
    for (; i >= 0 && kinds[i] != 'h'; i--) if (kinds[i] == 't' || kinds[i] == 'd') taken += widths[i];
    head = i;
    for (i = head - 1; i >= 0 && kinds[i] != 'h'; i--) {}
    if (head >= 0 && i < 0) for (i = 0; i < head; i++) if (kinds[i] == 'd') taken += widths[i];
    for (i = room + 1; i < count && kinds[i] != 'h'; i++) if (kinds[i] == 't' || kinds[i] == 'd') taken += widths[i];
    return taken < 1 ? 1 - taken : 0;
}
