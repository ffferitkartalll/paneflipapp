import CoreGraphics

final class FakeCardSlider: CardSliding {
    private(set) var taken: [CGWindowID] = []
    private(set) var distance: CGFloat = 0
    private(set) var ended: [String] = []

    func take(_ windows: [CGWindowID]) { taken = windows }
    func move(by distance: CGFloat) { self.distance = distance }
    private(set) var frames: [CGWindowID] = []
    private(set) var landing: CGFloat = 0
    private(set) var area = CGRect.zero
    func begin(in area: CGRect) { self.area = area }
    func takeFrames(_ windows: [CGWindowID]) { frames += windows }
    func land(at distance: CGFloat) { landing = distance; ended.append("land") }
    func drop() { ended.append("drop") }
}
