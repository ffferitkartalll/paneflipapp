/// Tells when the app in front moves the focus from one of its windows to another: the system posts no activation notice for that.
protocol FocusWatching: AnyObject {
    func start(onChange: @escaping () -> Void)
}
