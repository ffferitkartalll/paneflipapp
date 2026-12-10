import CoreGraphics
import Foundation

final class FakeArrivalHolder: ArrivalHolding {
    var onArrival: ((CGWindowID, pid_t) -> Void)?
    var places: [String: CGPoint] = [:]
    var released: [CGWindowID] = []

    func hold(_ places: [String: CGPoint]) { self.places = places }
    var taken: [CGWindowID] = []
    func take(_ window: CGWindowID) { taken.append(window) }
    func release(_ window: CGWindowID) { released.append(window) }
}
