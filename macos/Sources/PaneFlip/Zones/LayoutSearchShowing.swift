import AppKit

/// The search bar over the layout's Mission Control.
protocol LayoutSearchShowing: AnyObject {
    /// `bottom`: the room between the bar and the bottom of the display's usable area (the Dock, or the display's edge).
    func show(_ search: LayoutGridSearch, on screen: ScreenInfo, bottom: CGFloat)
    func hide()
    /// It comes in by itself: there is no card to go by.
    func arrive()
    /// As far in as the cards have come (0 to 1).
    func follow(_ progress: CGFloat)
    /// The bar's text field has the keys.
    var isEditing: Bool { get }
    /// An input method is composing in it.
    var isComposing: Bool { get }
    /// A key the tap kept from the system, handed to the text field.
    func edit(_ event: NSEvent)
    func blur()
}
