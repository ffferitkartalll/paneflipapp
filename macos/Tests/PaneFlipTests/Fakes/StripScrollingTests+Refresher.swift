import XCTest
import CoreGraphics
import PaneFlipCore

extension StripScrollingTests {
    final class Refresher: ZoneRefreshing {
        var onRefresh: () -> Void = {}
        func refreshZones() { onRefresh() }
        var presenterRefreshes = 0
        func refreshPresenters() { presenterRefreshes += 1 }
        func restoreWindows() {}
    }
}
