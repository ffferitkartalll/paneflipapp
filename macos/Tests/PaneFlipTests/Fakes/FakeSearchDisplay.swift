import AppKit

final class FakeSearchDisplay: LayoutSearchShowing {
    private(set) var search: LayoutGridSearch?
    private(set) var isShown = false
    var isEditing = false
    var isComposing = false
    private(set) var edited: [UInt16] = []

    func show(_ search: LayoutGridSearch, on screen: ScreenInfo, bottom: CGFloat) {
        self.search = search
        isShown = true
    }
    func hide() { isShown = false }
    private(set) var progress: [CGFloat] = []
    func arrive() { progress.append(1) }
    func follow(_ progress: CGFloat) { self.progress.append(progress) }
    func edit(_ event: NSEvent) { edited.append(event.keyCode) }
    func blur() { isEditing = false }
}
