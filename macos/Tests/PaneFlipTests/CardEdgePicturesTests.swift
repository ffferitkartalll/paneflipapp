import AppKit
import XCTest

@MainActor
final class CardEdgePicturesTests: XCTestCase {
    private func alpha(_ image: CGImage, x: Int, y: Int) -> CGFloat {
        NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)?.alphaComponent ?? 0
    }

    func testTheShadowAndTheLinesAreDrawnRoundTheZoneAndNothingInIt() throws {
        let picture = try XCTUnwrap(CardEdgePictures().picture(radius: ZoneCorner.radius, scale: 2))
        let middle = Int((picture.margin + picture.size.width / 2) * 2)
        let top = Int(picture.margin * 2)   // the edge, counted from the top of the picture
        let bottom = Int((picture.margin + picture.size.height) * 2)
        XCTAssertEqual(alpha(picture.image, x: middle, y: middle), 0, accuracy: 0.01)   // nothing where the zone is
        XCTAssertGreaterThan(alpha(picture.image, x: middle, y: top), 0.02)            // the light line inside the edge
        XCTAssertGreaterThan(alpha(picture.image, x: middle, y: bottom + 6), 0.02)     // the shadow below
    }
}
