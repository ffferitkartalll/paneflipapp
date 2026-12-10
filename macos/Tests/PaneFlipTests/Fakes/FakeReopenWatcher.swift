import CoreGraphics

final class FakeReopenWatcher: WindowReopenWatching {
    var onReopen: ((CGWindowID) -> Void)?
}
