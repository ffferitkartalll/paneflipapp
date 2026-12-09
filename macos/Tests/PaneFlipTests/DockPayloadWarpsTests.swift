import XCTest

final class DockPayloadWarpsTests: XCTestCase {
    func testTheFileHoldsTheSequenceTwiceAndEveryEntry() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let warps = try XCTUnwrap(DockPayloadWarps(file: file))

        warps.warp([WindowWarp(window: 77, size: CGSize(width: 800, height: 600), target: CGRect(x: 10, y: 20, width: 400, height: 300), clip: CGRect(x: 0, y: 0, width: 500, height: 400))])
        let data = try Data(contentsOf: file)

        func word(_ index: Int) -> UInt32 { data.withUnsafeBytes { $0.load(fromByteOffset: index * 4, as: UInt32.self) } }
        func float(_ index: Int) -> Float { data.withUnsafeBytes { $0.load(fromByteOffset: index * 4, as: Float.self) } }
        XCTAssertEqual(data.count, (2 + 11 + 2) * 4)
        XCTAssertEqual(word(0), word(13), "the sequence stands before and after")
        XCTAssertEqual(word(1), 1)
        XCTAssertEqual(word(2), 77)
        XCTAssertEqual(float(3), 800)
        XCTAssertEqual(float(5), 10)
        XCTAssertEqual(float(12), 400)
    }

    func testAnEmptyListClearsAndTheSequenceGrows() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let warps = try XCTUnwrap(DockPayloadWarps(file: file))
        warps.warp([])
        let first = try Data(contentsOf: file)
        warps.warp([])
        let second = try Data(contentsOf: file)

        XCTAssertEqual(first.count, 16)
        XCTAssertNotEqual(first, second)
    }
}
