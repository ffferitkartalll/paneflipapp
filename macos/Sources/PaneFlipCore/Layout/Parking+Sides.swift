import CoreGraphics

extension Parking {
    /// The sides of a display a window can wait at: those with no other display beside them.
    public struct Sides: Equatable {
        public let left: Bool
        public let right: Bool

        public init(left: Bool, right: Bool) {
            self.left = left
            self.right = right
        }

        /// Neither side: windows cannot wait out of sight, so the areas beyond the display's edges are left out.
        public var isEmpty: Bool { !left && !right }

        /// `wanted` when a window can wait there, else the other side; nil when neither.
        public func side(toward wanted: Side) -> Side? {
            let free: (Side) -> Bool = { $0 == .left ? self.left : self.right }
            if free(wanted) { return wanted }
            let other: Side = wanted == .left ? .right : .left
            return free(other) ? other : nil
        }
    }
}
