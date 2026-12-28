import XCTest

final class WindowManagerOptionTilingTests: XCTestCase {
    private var value: Bool?
    private var writes = 0
    private let suite = "PaneFlipTests.optionTiling"
    private lazy var defaults = UserDefaults(suiteName: suite)!

    override func setUp() { defaults.removePersistentDomain(forName: suite) }
    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func tiling() -> WindowManagerOptionTiling {
        WindowManagerOptionTiling(defaults: defaults, value: { self.value }, setValue: { self.value = $0; self.writes += 1 })
    }

    func testAnotherProcessPutsBackWhatTheSettingSaidBefore() {
        for before in [true, nil] as [Bool?] {
            value = before
            tiling().set(blocked: true)
            tiling().set(blocked: true)   // an app after a dead one keeps the first value
            XCTAssertEqual(value, false)
            tiling().set(blocked: false)   // the watcher
            XCTAssertEqual(value, before)
        }
    }

    func testASettingThatIsOffAlreadyIsNeverWritten() {
        value = false
        tiling().set(blocked: true)
        tiling().set(blocked: false)
        XCTAssertEqual(value, false)
        XCTAssertEqual(writes, 0)
    }

    func testOneTheUserSwitchedOnMeanwhileStaysOn() {
        value = nil
        tiling().set(blocked: true)
        value = true
        tiling().set(blocked: false)
        XCTAssertEqual(value, true)
    }
}
