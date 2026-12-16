import PaneFlipCore
import XCTest

final class ZonePlannerTests: XCTestCase {
    func testHomesFillTheRoomOfASecondDockThatEndsWithTheApp() {
        let repository = LayoutRepository(store: MemoryDocumentStore())
        let layout = repository.addLayout(for: "A|d1")
        let storage = StubSettingsStorage()
        var values = SettingsValues()
        values.gap = 0
        values.edgeMargin = 0
        storage.saved = values
        let planner = ZonePlanner(layouts: repository, settings: AppSettings(storage: storage), viewport: StripViewport())
        let full = CGRect(x: 0, y: 0, width: 1000, height: 500)
        let above = CGRect(x: 0, y: 0, width: 1000, height: 430)
        var screen = ScreenInfo(key: "A|d1", name: "A", size: full.size, cocoaFrame: full, cocoaVisibleFrame: above, axVisible: above)
        let zone = layout.strip.zoneIDs[0]
        XCTAssertEqual(planner.homes(on: [screen])[zone], above)
        screen.axVisibleAfterQuit = full
        XCTAssertEqual(planner.homes(on: [screen])[zone], full)
    }
}
