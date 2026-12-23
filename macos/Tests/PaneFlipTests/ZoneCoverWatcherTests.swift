import XCTest

final class ZoneCoverWatcherTests: XCTestCase {
    func testMissionControlAndTheEditorCoverAndUncover() {
        let screens = FakeScreens()
        var editing = false
        var changes: [Bool] = []
        let watcher = ZoneCoverWatcher(screens: screens, isScrolling: { false }, isEditing: { editing })
        watcher.onChange = { changes.append($0) }
        watcher.check()
        screens.isMissionControlActive = true
        watcher.check()
        watcher.check()
        screens.isMissionControlActive = false
        watcher.check()
        editing = true
        watcher.check()
        XCTAssertEqual(changes, [true, false, true])
    }
}
