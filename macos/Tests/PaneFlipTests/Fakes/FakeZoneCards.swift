import CoreGraphics

/// Cards where a test puts them; keeps where the keys pointed and clicked.
final class FakeZoneCards: ZoneCardPointing {
    var shown: [CGWindowID: CGRect] = [:]
    private(set) var hovers: [CGPoint] = []
    private(set) var clicks: [CGPoint] = []

    func frames(of windows: [CGWindowID]) -> [CGWindowID: CGRect] { shown.filter { windows.contains($0.key) } }
    func hover(at point: CGPoint) { hovers.append(point) }
    func click(at point: CGPoint) { clicks.append(point) }
    var labelFrames: [CGWindowID: CGRect] = [:]
    func labels() -> [CGWindowID: CGRect] { labelFrames }
    var outlineFrames: [CGWindowID: CGRect] = [:]
    func outlines() -> [CGWindowID: CGRect] { outlineFrames }
    func rects(of windows: [CGWindowID]) -> [CGWindowID: CGRect] { shown.filter { windows.contains($0.key) } }
    func sizes(of windows: [CGWindowID]) -> [CGWindowID: CGSize] { shown.filter { windows.contains($0.key) }.mapValues(\.size) }
}
