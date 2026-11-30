import PaneFlipCore
import XCTest

final class DockPayloadServiceTests: XCTestCase {
    private let owner = DockPayloadOwner(processIdentifier: 4242, executable: "/Applications/PaneFlip.app/Contents/MacOS/PaneFlip")
    private var directory: URL!
    private var ownerFile: URL!
    private var installer: FakeDockPayloadInstaller!
    private var dock: FakeDockProcess!
    private var service: DockPayloadService!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ownerFile = directory.appendingPathComponent("Dock/owner")
        installer = FakeDockPayloadInstaller()
        dock = FakeDockProcess()
        // The payload is put in on the caller's thread, so the tests see every try at once.
        service = DockPayloadService(installer: installer, dock: dock, owner: owner, ownerFile: ownerFile, background: { $0() })
        addTeardownBlock { [directory] in try? FileManager.default.removeItem(at: directory!) }
    }

    func testStartWritesWhoAskedAndPutsThePayloadIn() throws {
        service.start()

        XCTAssertEqual(try String(contentsOf: ownerFile, encoding: .utf8), owner.text)
        XCTAssertEqual(installer.installs, 1)
        XCTAssertTrue(dock.isWatching)
    }

    func testANewDockGetsThePayloadAgain() {
        service.start()
        dock.restart()

        XCTAssertEqual(installer.installs, 2)
    }

    func testStartTwicePutsThePayloadInOnce() {
        service.start()
        service.start()

        XCTAssertEqual(installer.installs, 1)
    }

    func testWhenTheOwnerFileCannotBeWrittenNothingIsPutIn() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data().write(to: directory.appendingPathComponent("Dock"))

        service.start()

        XCTAssertEqual(installer.installs, 0)
        XCTAssertFalse(dock.isWatching)
    }

    func testAFailedTryIsMadeAgainWhenDockComesBack() {
        installer.result = false
        service.start()
        installer.result = true
        dock.restart()

        XCTAssertEqual(installer.installs, 2)
    }

    func testADockWithAnOldPayloadIsRestartedOnce() {
        installer.current = false
        service.start()
        dock.restart()

        XCTAssertEqual(dock.dockRestarts, 1)
    }

    func testADockWithTheCurrentPayloadIsLeftAlone() {
        service.start()

        XCTAssertEqual(dock.dockRestarts, 0)
    }

    func testOnlyTheWindowsInAZoneAreListedForThePayload() throws {
        service = DockPayloadService(installer: installer, dock: dock, owner: owner, ownerFile: ownerFile,
                                     windowIDs: { [7, 3] }, background: { $0() })
        service.start()

        let listed = try String(contentsOf: directory.appendingPathComponent("Dock/windows"), encoding: .utf8)
        XCTAssertEqual(listed, "3\n7\n")
    }
}
