import CoreGraphics

/// Dims the cards of windows in Mission Control.
protocol WindowDimming: AnyObject {
    /// These are dimmed, and no others; they come back by themselves when Mission Control closes.
    func dim(_ windows: [CGWindowID])
}
