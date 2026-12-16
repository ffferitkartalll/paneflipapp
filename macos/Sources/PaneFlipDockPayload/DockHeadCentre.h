/// Where a head's number and its button stand (x), from our line in the head, a tile's width and the nearest line of the Dock's own to the right (INFINITY: none).
/// Before an icon: 0.44 of a tile from our line. With the Dock's line right after the head (no tile without a zone; measured: a tile from ours): midway between the two lines.
/// Between the two it follows the Dock's line, which moves a tile as the first icon's place opens or the last one's closes: a threshold would make the number jump.
static inline double DockHeadCentre(double line, double tile, double dockLine) {
    double gap = (dockLine - line) / tile, empty = 1.02, icon = 2;
    if (gap <= empty) return line + gap * tile / 2;
    if (!(gap < icon)) return line + tile * 0.44;
    return line + tile * (empty / 2 + (0.44 - empty / 2) * (gap - empty) / (icon - empty));
}
