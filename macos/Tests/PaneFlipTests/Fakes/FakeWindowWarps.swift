import CoreGraphics

final class FakeWindowWarps: WindowWarping {
    private(set) var sent: [[WindowWarp]] = []
    var last: [WindowWarp]? { sent.last }
    func warp(_ warps: [WindowWarp]) { sent.append(warps) }
    private(set) var landings = 0
    func land() { landings += 1 }
}
