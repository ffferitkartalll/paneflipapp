import CoreGraphics
import Foundation

/// The cards where the Dock itself draws Mission Control (macOS 26): its payload is told in words (`DockExposeCards`), which it takes one after the other, so
/// what follows a word finds it done, and the pointer does not move.
final class DockZoneCards: ZoneCardPointing, CardSliding, CardChoosing {
    /// The payload's numbers for them.
    private enum Word: Int32 { case take = 1, move, drop, hover, click }
    private var port: CFMessagePort?

    var choosing: ((CGPoint, @escaping () -> Void) -> Bool)?

    /// The Dock draws each icon and name in a window of its own, at layer 17.
    func labels() -> [CGWindowID: CGRect] { systemWindows(of: "Dock", layer: 17) }

    /// Its frame round the card under the pointer is no window: the payload hides it while cards are taken.
    func outlines() -> [CGWindowID: CGRect] { [:] }

    func hover(at point: CGPoint, then: @escaping () -> Void) {
        send(.hover, [point])
        then()
    }

    func click(at point: CGPoint) {
        let click = { [self] in send(.click, [point]) }
        if choosing?(point, click) != true { click() }
    }

    func take(_ windows: [CGWindowID]) { send(.take, windows) }
    func takeFrames(_ windows: [CGWindowID]) {}
    func begin(in area: CGRect) {}
    func move(by distance: CGFloat) { send(.move, [distance]) }
    func land() {}   // the payload draws the taken cards as moved wherever the Dock lays them
    func drop() { send(.drop, [CGFloat]()) }

    private func send<Value: BitwiseCopyable>(_ word: Word, _ values: [Value]) {
        if port.map(CFMessagePortIsValid) != true { port = CFMessagePortCreateRemote(nil, "dev.paneflip.dockCards" as CFString) }   // a new Dock has a new one
        guard let port else { return }
        CFMessagePortSendRequest(port, word.rawValue, values.withUnsafeBytes { Data($0) } as CFData, 0.1, 0, nil, nil)
    }
}
