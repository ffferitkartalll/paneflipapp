import CoreGraphics

/// One window drawn scaled and cropped: `target` is where the whole window (of `size`) is drawn, `clip` the only area it may show in; all in Accessibility coordinates.
struct WindowWarp: Equatable {
    let window: CGWindowID
    let size: CGSize
    let target: CGRect
    let clip: CGRect
}
