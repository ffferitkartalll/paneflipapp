import XCTest

final class HIDMissionControlGestureTests: XCTestCase {
    private var swipes: [Int] = []
    private var dock: Bool? = false
    private var dockWrites = 0
    private var trackpad = [0, 2]
    private let suite = "PaneFlipTests.gesture"
    private lazy var defaults = UserDefaults(suiteName: suite)!

    override func setUp() { defaults.removePersistentDomain(forName: suite) }
    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func gesture() -> HIDMissionControlGesture {
        HIDMissionControlGesture(defaults: defaults, swipe: { self.swipes.append($0); return true }, trackpadSetting: { self.trackpad },
                                 dockValue: { self.dock }, setDockValue: { self.dock = $0; self.dockWrites += 1 })
    }

    func testNothingIsWrittenWhenNothingWasChanged() {
        XCTAssertFalse(gesture().set(on: false))
        XCTAssertEqual(swipes, [])
        XCTAssertEqual(dockWrites, 0)
    }

    func testAnotherProcessPutsBackWhatTheKeySaidBefore() {
        for before in [false, true, nil] as [Bool?] {
            dock = before
            XCTAssertTrue(gesture().set(on: true))
            XCTAssertTrue(gesture().set(on: true), "an app after a dead one keeps the first value")
            XCTAssertEqual(dock, true)
            XCTAssertFalse(gesture().set(on: false))   // the watcher
            XCTAssertEqual(dock, before)
        }
    }

    func testWhatTheUserSetMeanwhileStays() {
        for (was, set) in [(false, true), (true, false)] {
            dock = was
            trackpad = was ? [2, 2] : [0, 0]
            _ = gesture().set(on: true)
            dock = set   // System Settings writes both
            trackpad = set ? [2, 2] : [0, 0]
            _ = gesture().set(on: false)
            XCTAssertEqual(dock, set)
        }
    }
}
