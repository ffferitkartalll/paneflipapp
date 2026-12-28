import XCTest

final class DockZoneGrouperTests: XCTestCase {
    func testTheFirstLaunchMakesTheFolderItsFilesGoTo() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("PaneFlip/Dock")

        _ = DockZoneGrouper(folder: folder)

        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("label-paneflip").path))
    }
}
