import Testing
@testable import PaneFlipCore

struct DockScrollTests {
    @Test func aWheelGoesByWhereThePointerIsNow() {
        var scroll = DockScroll()
        for wheel in [WheelKind.notch, .smooth, .freeSpin] {
            let taken = [true, false, true].map { over in scroll.takes(wheel, phase: 0, overDock: { over }) }
            #expect(taken == [true, false, true])
        }
    }

    @Test func aSwipeBegunOverAWindowStaysTheWindowsWithItsGlide() {
        var scroll = DockScroll()
        let taken = [(1, false), (2, true), (4, true), (0, true)].map { phase, over in scroll.takes(.fingers, phase: phase, overDock: { over }) }
        #expect(taken == [false, false, false, false])
    }

    @Test func aSwipeBegunOverADockStaysTheDocksUntilTheNextOne() {
        var scroll = DockScroll()
        let taken = [(128, true), (1, true), (2, false), (4, false), (0, false), (128, false)].map { phase, over in scroll.takes(.fingers, phase: phase, overDock: { over }) }
        #expect(taken == [true, true, true, true, true, false])
    }
}
