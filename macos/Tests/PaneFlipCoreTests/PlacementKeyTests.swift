import XCTest
import PaneFlipCore

final class PlacementKeyTests: XCTestCase {
    func testTheKeysOfTheChoiceAreNamedByKeyCode() {
        XCTAssertEqual(PlacementKey(keyCode: 123), .move(.left))
        XCTAssertEqual(PlacementKey(keyCode: 124), .move(.right))
        XCTAssertEqual(PlacementKey(keyCode: 125), .move(.down))
        XCTAssertEqual(PlacementKey(keyCode: 126), .move(.up))
        XCTAssertEqual(PlacementKey(keyCode: 36), .confirm)
        XCTAssertEqual(PlacementKey(keyCode: 76), .confirm, "the keypad's Enter")
        XCTAssertEqual(PlacementKey(keyCode: 53), .cancel)
        XCTAssertNil(PlacementKey(keyCode: 0))
    }

    func testTheModifierKeysOfTheShortcutAreTakenFromItsKeys() {
        XCTAssertEqual(KeyChord.modifiers(of: .formerZoneEdgeEdit), [.capsLock, .option, .control])
        XCTAssertEqual(KeyChord(.zoneUp), KeyChord(modifiers: [.option, .control], keyCode: 34))
        XCTAssertNil(KeyChord.modifiers(of: .scrollRight), "an arrow key is not a modifier")
        XCTAssertNil(KeyChord.modifiers(of: SnapTrigger(keys: [])))
    }
}
