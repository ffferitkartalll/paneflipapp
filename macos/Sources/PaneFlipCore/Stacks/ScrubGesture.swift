import CoreGraphics
import Foundation

/// One swipe, followed finger by finger: how far the fingers have taken the content (to the right is positive) and how fast they were going when they lifted. Value type; pure.
public struct ScrubGesture: Equatable {
    /// How far the content has been taken, in points.
    public private(set) var offset: CGFloat = 0
    private var samples: [(time: TimeInterval, offset: CGFloat)] = []
    private var limits: ClosedRange<CGFloat> = -.infinity ... .infinity
    /// Where the fingers took hold again (see `resume`): what counts as a swipe is what they did since.
    private var resumedAt: CGFloat = 0

    /// A fast flick counts from this speed (points per second) and this distance, whatever the zone's width.
    public static let flickSpeed: CGFloat = 450
    public static let flickDistance: CGFloat = 24
    /// A slow swipe counts from this share of the way.
    public static let dragShare: CGFloat = 0.3
    /// The speed is read over this long.
    private static let window: TimeInterval = 0.09

    public init() {}

    public static func == (a: ScrubGesture, b: ScrubGesture) -> Bool { a.offset == b.offset }

    /// Keeps the offset inside `range` from now on; the fingers going on past an end change nothing.
    public mutating func limit(to range: ClosedRange<CGFloat>) {
        limits = range
        offset = min(max(offset, range.lowerBound), range.upperBound)
    }

    /// The fingers came down again while the content still glided: the swipe goes on from where the content is (`offset`), and the speed
    /// of the earlier swipe is forgotten.
    public mutating func resume(at offset: CGFloat) {
        self.offset = min(max(offset, limits.lowerBound), limits.upperBound)
        resumedAt = self.offset
        samples = []
    }

    public mutating func add(_ delta: CGFloat, at time: TimeInterval) {
        offset = min(max(offset + delta, limits.lowerBound), limits.upperBound)
        samples.append((time, offset))
        samples.removeAll { time - $0.time > Self.window * 3 }
    }

    /// The speed the fingers had at the end, in points per second.
    public var speed: CGFloat {
        guard let last = samples.last, let first = samples.first(where: { last.time - $0.time <= Self.window }), last.time > first.time else { return 0 }
        return (last.offset - first.offset) / CGFloat(last.time - first.time)
    }

    /// How far the fingers carry the content after they lift: a fast flick goes on a little further.
    public static let coast: TimeInterval = 0.15

    /// The swipe is a flick: fast enough, far enough, and the fingers still going the way they went.
    public var isFlick: Bool { abs(speed) >= Self.flickSpeed && abs(offset - resumedAt) >= Self.flickDistance && speed * (offset - resumedAt) > 0 }

    /// Where the content would come to rest if it were let go now: where it is, and a fast flick adds the distance it would still go.
    public var landing: CGFloat {
        isFlick ? offset + speed * CGFloat(Self.coast) : offset
    }
}
