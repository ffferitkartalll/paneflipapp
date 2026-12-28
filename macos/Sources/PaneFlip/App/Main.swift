/// The app, or, when the app starts a copy of itself to watch over it, the watcher (`RestoreWatcher`), which shows nothing.
@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains(RestoreWatcherLink.argument) {
            RestoreWatcher(windows: AXWindowSystem(screens: CGSScreenProvider()), capsLock: HIDCapsLockControl(), gesture: HIDMissionControlGesture(),
                           optionTiling: WindowManagerOptionTiling(), dock: RunningDockProcess())
                .run()
            return
        }
        RestoreLock.holdAsApp()
        PaneFlipApp.main()
    }
}
