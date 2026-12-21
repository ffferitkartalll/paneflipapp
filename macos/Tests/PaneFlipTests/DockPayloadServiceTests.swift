import PaneFlipCore
import XCTest

final class DockPayloadServiceTests: XCTestCase {
    private let owner = DockPayloadOwner(processIdentifier: 4242, executable: "/Applications/PaneFlip.app/Contents/MacOS/PaneFlip")
    private var directory: URL!
    private var ownerFile: URL!
    private var installer: FakeDockPayloadInstaller!
    private var dock: FakeDockProcess!
    private var windowManager: FakeDockProcess!
    private var service: DockPayloadService!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ownerFile = directory.appendingPathComponent("Dock/owner")
        installer = FakeDockPayloadInstaller()
        dock = FakeDockProcess()
        windowManager = FakeDockProcess()
        // The payload is put in on the caller's thread, so the tests see every try at once.
        service = DockPayloadService(installer: installer, dock: dock, windowManager: windowManager, owner: owner, ownerFile: ownerFile, waitForSlide: {}, background: { $0() }, main: { $0() })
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

    func testANewWindowManagerGetsTheLoaderAgain() {
        service.start()
        windowManager.restart()   // without the loader's changes the system's gesture would open the whole Mission Control

        XCTAssertEqual(installer.installs, 2)
    }

    func testTheZoneAreaIsReadyOnlyWhenTheLoaderSucceeded() {
        installer.zoneArea = false
        service.start()
        XCTAssertFalse(service.isZoneAreaReady)

        installer.zoneArea = true
        windowManager.restart()
        XCTAssertTrue(service.isZoneAreaReady)

        installer.zoneArea = false
        windowManager.restart()   // the new WindowManager has none of the loader's changes
        XCTAssertFalse(service.isZoneAreaReady)
    }

    func testTheLoaderIsNotRunWithoutThePayload() {
        installer.result = false
        service.start()

        XCTAssertEqual(installer.zoneAreaInstalls, 0)
        XCTAssertFalse(service.isZoneAreaReady)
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
        XCTAssertFalse(service.isPayloadReady, "an old payload is not ready")
    }

    func testThePayloadIsReadyOnlyWhileTheDockHoldsIt() {
        installer.result = false
        service.start()
        XCTAssertFalse(service.isPayloadReady)

        installer.result = true
        dock.restart()
        XCTAssertTrue(service.isPayloadReady)

        installer.result = false
        dock.restart()
        XCTAssertFalse(service.isPayloadReady)
    }

    func testTheDockThatRunsIsRestartedOnceAfterThePayloadWentIn() {
        service.start()
        service.restartDockSlidingAway()

        XCTAssertEqual(dock.dockRestarts, 1)
    }

    func testTheDockIsRestartedAlsoWhenThePayloadDidNotGoIn() {
        installer.result = false
        service.start()
        service.restartDockSlidingAway()

        XCTAssertEqual(dock.dockRestarts, 1)
    }

    func testADockWithTheCurrentPayloadIsLeftAlone() {
        service.start()

        XCTAssertEqual(dock.dockRestarts, 0)
    }

}
