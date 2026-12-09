import CoreGraphics
import Foundation
import PaneFlipCore

/// Records what the scroll stage is asked to do; the test decides when the windows are "ready".
final class FakeScrollStage: ScrollStaging {
    private(set) var begun: [[ScrollWindow]] = []
    private(set) var shifts: [CGFloat] = []
    private(set) var finished = 0
    var coversAtOnce = true
    private var covers: [() -> Void] = []

    func begin(windows: [ScrollWindow], on screen: ScreenInfo, side: Parking.Sides, covered: @escaping () -> Void) {
        begun.append(windows)
        if coversAtOnce { covered() } else { covers.append(covered) }
    }

    func follow(shift: CGFloat) { shifts.append(shift) }

    /// The clock a glide is read at: the test's own.
    var clock: () -> TimeInterval = { 0 }
    func glide(_ shift: @escaping (TimeInterval) -> CGFloat) { shifts.append(shift(clock())) }

    private(set) var landings = 0
    var places = false
    func land() -> Bool { landings += 1; return places }

    func finish(completion: @escaping () -> Void) { finished += 1; completion() }

    /// How many times the scroll went on after all.
    private(set) var kept = 0
    func keep() { kept += 1 }

    /// The windows are ready now.
    func cover() { covers.forEach { $0() }; covers = [] }
}
