import XCTest

final class RestoreLockTests: XCTestCase {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("restore-\(UUID().uuidString).lock")

    override func tearDown() { try? FileManager.default.removeItem(at: file) }

    func testAWatcherRestoresWhenNoCopyComes() {
        XCTAssertTrue(RestoreLock.takeAsWatcher(at: file, notBefore: Date() + 0.05))
    }

    func testACopyStartedInTheEndedOnesPlaceKeepsTheWatcherFromRestoring() {
        var held: Int32 = -1
        let started = expectation(description: "the new copy holds the lock")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { [file] in
            held = RestoreLock.holdAsApp(at: file)
            started.fulfill()
        }
        XCTAssertFalse(RestoreLock.takeAsWatcher(at: file, notBefore: Date() + 0.4))
        wait(for: [started], timeout: 1)
        close(held)
    }
}
