import CoreGraphics
import Foundation
import Testing
@testable import PaneFlipCore

struct ZoneGlyphTests {
    private let a = UUID(), b = UUID(), beyond = UUID()
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 500)

    @Test func drawsTheScreenAtTheGivenSize() {
        let glyph = ZoneGlyph(zones: [(a, CGRect(x: 0, y: 0, width: 500, height: 500)), (b, CGRect(x: 500, y: 0, width: 500, height: 500))],
                              screen: screen, screenSize: CGSize(width: 100, height: 50))
        #expect(glyph.size == CGSize(width: 100, height: 50))
        #expect(glyph.cells.map(\.rect).contains(CGRect(x: 50, y: 0, width: 50, height: 50)))
        #expect(glyph.cells.allSatisfy { $0.isOnScreen })
    }

    @Test func zonesBeyondTheEdgeWidenThePictureAndShiftTheScreen() {
        let glyph = ZoneGlyph(zones: [(a, screen), (beyond, CGRect(x: -500, y: 0, width: 500, height: 500))],
                              screen: screen, screenSize: CGSize(width: 100, height: 50))
        #expect(glyph.size.width == 150)
        #expect(glyph.screen == CGRect(x: 50, y: 0, width: 100, height: 50))
        #expect(glyph.cells.first(where: { $0.id == beyond })?.isOnScreen == false)
    }
}
