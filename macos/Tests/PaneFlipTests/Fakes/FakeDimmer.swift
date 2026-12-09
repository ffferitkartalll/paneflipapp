import CoreGraphics

final class FakeDimmer: WindowDimming {
    private(set) var dimmed: Set<CGWindowID> = []
    func dim(_ windows: [CGWindowID]) { dimmed = Set(windows) }
}
