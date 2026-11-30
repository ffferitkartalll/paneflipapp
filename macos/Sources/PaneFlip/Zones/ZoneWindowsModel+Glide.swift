import CoreGraphics

extension ZoneWindowsModel {
    /// Where a card stands as the grid opens (and closes) at `appear`, in the zone: its middle, and how much it is scaled from its cell's size. From over its window (`from`,
    /// scaled to the window's shape and size) to the middle of its cell; a card that is carried is a little larger, where the pointer has it. `CardGlide` places the card so, and
    /// the zone's edge follows the front card so (`ZoneEdgeView`).
    static func glide(cell: CGRect, from: CGRect?, appear: CGFloat, carried: Bool, carriedAt: CGPoint) -> (centre: CGPoint, scale: CGSize) {
        let size = cell.size
        let start = from.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: cell.midX, y: cell.midY)
        let startScale = CGSize(width: from.map { size.width > 0 ? $0.width / size.width : 1 } ?? 1, height: from.map { size.height > 0 ? $0.height / size.height : 1 } ?? 1)
        guard !carried else { return (carriedAt, CGSize(width: 1.04, height: 1.04)) }
        let place = CGPoint(x: start.x + (cell.midX - start.x) * appear, y: start.y + (cell.midY - start.y) * appear)
        return (place, CGSize(width: startScale.width + (1 - startScale.width) * appear, height: startScale.height + (1 - startScale.height) * appear))
    }

    /// The card that carries the zone's edge (`edgeCard`) as it stands now, in the zone, with its corners; none while the grid is not over the zone.
    var edgeCardFrame: (rect: CGRect, radius: CGFloat)? {
        guard let id = edgeCard, let index = cards.firstIndex(where: { $0.id == id }) else { return nil }
        let cells = cells
        guard cells.indices.contains(index) else { return nil }
        let cell = cells[index]
        let glide = Self.glide(cell: cell, from: origins[id], appear: appear, carried: carried == id, carriedAt: carriedAt)
        let size = CGSize(width: cell.width * glide.scale.width, height: cell.height * glide.scale.height)
        let radius = ZoneWindowsCard.radius(of: pictures[id], in: cell.size) * (glide.scale.width + glide.scale.height) / 2
        return (CGRect(x: glide.centre.x - size.width / 2, y: glide.centre.y - size.height / 2, width: size.width, height: size.height), radius)
    }
}
