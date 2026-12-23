import CoreGraphics
import Foundation

/// A screen's zones, those beyond its edges too, drawn small in a row: the little picture of the layout.
public struct ZoneGlyph: Equatable {

    public let size: CGSize
    /// Where the screen itself lies in the picture.
    public let screen: CGRect
    public let cells: [Cell]

    /// `zones` and `screen` are in the same coordinates; the screen is drawn `screenSize` big, the zones beyond its edges at the same scale.
    public init(zones: [(id: UUID, rect: CGRect)], screen: CGRect, screenSize: CGSize) {
        func joined(_ a: CGRect, _ b: CGRect) -> CGRect {
            CGRect(x: min(a.minX, b.minX), y: screen.minY, width: max(a.maxX, b.maxX) - min(a.minX, b.minX), height: screen.height)
        }
        let all = zones.map(\.rect).reduce(screen, joined)
        let sx = screen.width > 0 ? screenSize.width / screen.width : 0
        let sy = screen.height > 0 ? screenSize.height / screen.height : 0
        func scaled(_ r: CGRect) -> CGRect {
            CGRect(x: (r.minX - all.minX) * sx, y: (r.minY - all.minY) * sy, width: r.width * sx, height: r.height * sy)
        }
        size = CGSize(width: all.width * sx, height: all.height * sy)
        self.screen = scaled(screen)
        cells = zones.map {
            Cell(id: $0.id, rect: scaled($0.rect), isOnScreen: $0.rect.intersection(screen).width > 1)
        }
    }
}
