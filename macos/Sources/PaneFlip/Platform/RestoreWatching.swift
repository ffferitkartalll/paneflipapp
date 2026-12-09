/// The watcher that puts macOS back to normal when the app is gone: told where the windows held go.
protocol RestoreWatching {
    func send(_ homes: [WindowHome])
}
