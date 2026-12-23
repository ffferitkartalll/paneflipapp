import CoreGraphics

/// The commands go as the other posted events do, in the event's user data (the loader's `cardCommandMark`, `cardTake` and the rest).
extension PostedZoneCards: CardSliding {
    func take(_ windows: [CGWindowID]) { send(1, windows) }
    func takeFrames(_ windows: [CGWindowID]) {
        takenFrames = Array(WarpScrollStage.frames(of: windows).values)   // before they are hidden
        send(5, windows)
    }
    func begin(in area: CGRect) {
        held = true
        send(6, [corner(CGPoint(x: area.minX, y: area.minY))])
        send(7, [corner(CGPoint(x: area.maxX, y: area.maxY))])
    }
    func move(by distance: CGFloat) {
        movedBy = distance
        send(2, [sixteenths(distance)])
    }
    // Not as a mouse move: those are merged on their way, and a command merged away leaves its card behind.
    func land() { send(3, [0]) }
    func drop() {
        held = false
        send(4, [0])
    }

    private func corner(_ point: CGPoint) -> UInt32 {
        UInt32(UInt16(bitPattern: Int16(clamping: Int(point.x)))) << 16 | UInt32(UInt16(bitPattern: Int16(clamping: Int(point.y))))
    }

    private func sixteenths(_ distance: CGFloat) -> UInt32 { UInt32(bitPattern: Int32((distance * 16).rounded())) }

    private func send(_ command: Int64, _ values: [UInt32]) {
        guard let pointer = CGEvent(source: nil)?.location else { return }   // where it is, so no card's hover changes
        post([.otherMouseUp], at: pointer, marks: values.map { 0x5046 << 48 | command << 32 | Int64($0) })
    }
}
