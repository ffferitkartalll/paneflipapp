/// The mouse over the cards of the layout's Mission Control, which the system's own handles: only told, nothing is taken.
protocol CardDragWatching: AnyObject {
    /// The left button went down, moved while down, and went up (`up`); where the pointer is then is the screens' to say.
    func start(down: @escaping () -> Void, dragged: @escaping () -> Void, up: @escaping () -> Void)
    func stop()
}
