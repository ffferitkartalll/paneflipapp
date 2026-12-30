import PaneFlipCore
import XCTest

final class DockEditorButtonFileTests: XCTestCase {
    func testTheFileIsThereOnlyWhileTheEditorIsOpen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("editor")
        try "left by a run that ended".write(to: file, atomically: true, encoding: .utf8)

        let port = DockEditorButtonFile(folder: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))

        port.show([DockEditorButton(code: -20, symbol: "xmark", title: "Close")], on: "D1")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "D1\n-20 1 xmark Close\n")
        port.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}
