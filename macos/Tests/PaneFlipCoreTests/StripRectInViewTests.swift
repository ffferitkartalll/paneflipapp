import XCTest
@testable import PaneFlipCore

final class StripRectInViewTests: XCTestCase {
    func testEveryZoneOfEveryScreenOfTheStripStandsOnTheDisplayThere() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let strip = StripLayout(leading: [Overflow(width: 0.5)], root: .leaf(UUID()), trailing: [Overflow(width: 1), Overflow(width: 0.25)])
        let geometry = StripGeometry(strip: strip, screen: screen, gap: 10, margin: 10)
        for zone in geometry.zones(offset: 0) {
            let rect = geometry.rectInView(of: zone.id)
            XCTAssertTrue(rect.map { screen.contains($0) } ?? false, "\(String(describing: rect))")
        }
        XCTAssertNil(geometry.rectInView(of: UUID()))
    }
}
