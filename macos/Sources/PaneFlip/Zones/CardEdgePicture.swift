import CoreGraphics

/// The edge and the shadow of a card (`CardEdge`) drawn once round a small rounded rectangle with given corners, to be stretched round any rectangle with those corners: the
/// corners as they are, the sides stretched along. Nothing is drawn at a frame's step but the stretch: no blur is worked out again. `image` is `size` plus `margin` on every
/// side.
struct CardEdgePicture {
    let image: CGImage
    /// Pixels per point of the pictures.
    let scale: CGFloat
    /// How far the shadow reaches beyond the edge, in points.
    let margin: CGFloat
    /// The rounded rectangle the pictures were drawn round, in points: as small as its corners allow, with a point in the middle to stretch.
    let size: CGSize
}
