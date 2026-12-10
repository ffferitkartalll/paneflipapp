import PaneFlipCore
import XCTest

final class WarpScrollStageTests: XCTestCase {
    private let screen = ScreenInfo(key: "d|d1", name: "Display", size: CGSize(width: 1000, height: 800),
                                    cocoaFrame: CGRect(x: 0, y: 0, width: 1000, height: 800),
                                    cocoaVisibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 770),
                                    axVisible: CGRect(x: 0, y: 30, width: 1000, height: 770))

    func testEveryWindowIsDrawnWhereItsZoneStandsInOneGoAndLetGoAtTheEnd() {
        let warps = FakeWindowWarps()
        let stage = WarpScrollStage(warps: warps)
        let on = ScrollWindow(ref: .fake(1, pid: 10), rect: CGRect(x: 100, y: 30, width: 400, height: 770))
        let beyond = ScrollWindow(ref: .fake(2, pid: 20), rect: CGRect(x: 1100, y: 30, width: 400, height: 770))
        var covered = false
        stage.begin(windows: [on, beyond], on: screen, side: Parking.Sides(left: false, right: true)) { covered = true }
        stage.follow(shift: -300.4)

        XCTAssertEqual(warps.last?.map(\.window), [1, 2])
        XCTAssertEqual(warps.last?.map(\.target.minX), [-200, 800])
        stage.follow(shift: -600)
        XCTAssertEqual(warps.last?.first?.target.minX, 999, "a window gone out of view keeps a point at the edge where windows wait")
        XCTAssertEqual(warps.last?.first?.clip, CGRect(x: 0, y: 30, width: 1000, height: 770))
        stage.glide { _ in 50 }   // drawn by the refresh thread from now on, until the finish
        XCTAssertTrue(stage.land())
        XCTAssertEqual(warps.landings, 1)
        var finished = false
        stage.finish { finished = true }
        XCTAssertTrue(finished)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(covered)
    }

    func testAWindowComingToTheFrontSlidesWhileTheLayoutMovesAndTheOneLeavingGoesOut() {
        let warps = FakeWindowWarps()
        var time: TimeInterval = 0
        let stage = WarpScrollStage(warps: warps, now: { time })
        let zone = CGRect(x: 100, y: 30, width: 400, height: 770)
        let left = zone.offsetBy(dx: -499, dy: 0), right = zone.offsetBy(dx: 899, dy: 0)
        stage.begin(windows: [ScrollWindow(ref: .fake(1, pid: 10), rect: zone, from: left),
                              ScrollWindow(ref: .fake(2, pid: 20), rect: zone, to: right)],
                    on: screen, side: Parking.Sides(left: true, right: true)) {}
        XCTAssertEqual(warps.last?.map(\.target.minX), [-399, 100])
        time = 0.11
        stage.follow(shift: 100)   // each is part of the way, and the incoming one goes with the layout
        XCTAssertEqual(warps.last?.map(\.target.minX), [125, 887])
        time = 1
        stage.follow(shift: 100)
        XCTAssertEqual(warps.last?.map(\.target.minX), [200, 999])
        stage.finish {}
    }
}
