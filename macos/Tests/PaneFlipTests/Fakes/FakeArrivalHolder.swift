import CoreGraphics
import Foundation

final class FakeArrivalHolder: ArrivalHolding {
    var onArrival: ((CGWindowID, pid_t) -> Void)?
    var places: [String: CGPoint] = [:]
    var released: [CGWindowID] = []

    func hold(_ places: [String: CGPoint]) { self.places = places }
    var hidden: [CGWindowID: CGPoint] = [:]
    func holdHidden(_ places: [CGWindowID: CGPoint]) { hidden = places }
    var onRestoring: ((CGWindowID) -> Void)?
    var minimized: [CGWindowID] = []
    func holdMinimized(_ windows: [CGWindowID]) { minimized = windows }
    var restores = 0
    func restore() { restores += 1 }
    var taken: [CGWindowID] = []
    func take(_ window: CGWindowID) { taken.append(window) }
    func release(_ window: CGWindowID) { released.append(window) }
}
