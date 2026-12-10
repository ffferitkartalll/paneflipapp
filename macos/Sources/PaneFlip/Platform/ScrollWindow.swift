import CoreGraphics

/// A window that moves with the layout while it scrolls, with where its zone stood when the scroll began (top-left origin).
struct ScrollWindow {
    let ref: WindowRef
    let rect: CGRect
    /// It comes to the front of its zone while the layout scrolls: it slides in from here.
    var from: CGRect? = nil
    /// It leaves the front meanwhile: it slides here, out of the layout.
    var to: CGRect? = nil
}
