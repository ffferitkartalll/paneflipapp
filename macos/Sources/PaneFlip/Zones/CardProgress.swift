import CoreGraphics
import Foundation

/// How far Mission Control has come, told by the height of one card: the window's own height at 0, the card's at 1. The system draws the cards
/// where the fingers have them, so what follows this follows the fingers, in and out.
struct CardProgress {
    let home: CGFloat
    /// The card's height; a guess until it has once come to rest.
    private(set) var card: CGFloat
    private var last: CGFloat
    private var still: TimeInterval = 0

    init(home: CGFloat, card: CGFloat) {
        self.home = home
        self.card = card
        last = home
    }

    /// `touching`: fingers on the trackpad, which may hold it half way.
    mutating func progress(height: CGFloat, at time: TimeInterval, touching: Bool) -> CGFloat {
        if abs(height - last) >= 1 || touching {
            last = height
            still = time
        } else if time - still > 0.15, home - height > 20 {   // zones with more windows make smaller cards: any rest well off home is it
            card = height   // at rest, open
        }
        return min(max((home - height) / max(home - card, 1), 0), 1)
    }
}
