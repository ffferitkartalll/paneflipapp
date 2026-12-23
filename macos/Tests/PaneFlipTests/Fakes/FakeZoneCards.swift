import CoreGraphics

/// Cards where a test puts them; keeps where the keys pointed and clicked.
final class FakeZoneCards: ZoneCardPointing {
    var shown: [CGWindowID: CGRect] = [:]
    /// Cards off every display.
    var beyond: [CGWindowID: CGRect] = [:]
    private(set) var hovers: [CGPoint] = []
    private(set) var clicks: [CGPoint] = []
    /// Keeps what `hover` is given instead of running it, for the test to run.
    var holdsHovers = false
    private(set) var heldHovers: [(point: CGPoint, then: () -> Void)] = []

    func frames(of windows: [CGWindowID]) -> [CGWindowID: CGRect] { shown.filter { windows.contains($0.key) } }
    func hover(at point: CGPoint, then: @escaping () -> Void) {
        hovers.append(point)
        if holdsHovers { heldHovers.append((point, then)) } else { then() }
    }
    func click(at point: CGPoint) { clicks.append(point) }
    var labelFrames: [CGWindowID: CGRect] = [:]
    func labels() -> [CGWindowID: CGRect] { labelFrames }
    var outlineFrames: [CGWindowID: CGRect] = [:]
    func outlines() -> [CGWindowID: CGRect] { outlineFrames }
    func rects(of windows: [CGWindowID]) -> [CGWindowID: CGRect] {
        shown.filter { windows.contains($0.key) }.merging(beyond.filter { windows.contains($0.key) }) { shown, _ in shown }
    }
    func sizes(of windows: [CGWindowID]) -> [CGWindowID: CGSize] { shown.filter { windows.contains($0.key) }.mapValues(\.size) }
}
