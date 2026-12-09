import CoreGraphics

/// A window that moves with the layout while it scrolls, with where its zone stood when the scroll began (top-left origin).
struct ScrollWindow {
    let ref: WindowRef
    let rect: CGRect
}
