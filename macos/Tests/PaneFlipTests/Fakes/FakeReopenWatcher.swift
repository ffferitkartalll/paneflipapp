import CoreGraphics

final class FakeReopenWatcher: WindowReopenWatching {
    var onOrder: ((CGWindowID) -> Void)?
    var onReopen: ((CGWindowID) -> Void)?
}
