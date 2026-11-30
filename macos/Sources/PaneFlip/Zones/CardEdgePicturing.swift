import CoreGraphics

/// The edge and the shadow of a card for corners of a radius at a pixel scale, in the appearance in use (see `CardEdgePicture`).
protocol CardEdgePicturing: AnyObject {
    func picture(radius: CGFloat, scale: CGFloat) -> CardEdgePicture?
    /// Called when the pictures were dropped (the appearance changed): they are drawn again when asked for.
    var onChange: (() -> Void)? { get set }
}
