import Foundation
import notify

/// Hands warps to the payload in the Dock: written to the `warp` file next to the owner file (a sequence number before and after, so a read that tore is thrown away), then a
/// notification wakes the payload at once, which is cheap enough for every frame. The payload also clears everything by itself when this process ends.
final class DockPayloadWarps: WindowWarping {
    /// The payload takes at most this many windows at once.
    static let capacity = 64
    private let descriptor: Int32
    private var sequence: UInt32 = 0

    init?(file: URL = DockPayloadService.defaultOwnerFile.deletingLastPathComponent().appendingPathComponent("warp")) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)   // made before the payload service runs
        let descriptor = open(file.path, O_WRONLY | O_CREAT, 0o600)
        guard descriptor >= 0 else { return nil }
        self.descriptor = descriptor
    }

    deinit { close(descriptor) }

    func warp(_ warps: [WindowWarp]) {
        sequence &+= 1
        let data = Self.encode(warps.prefix(Self.capacity), sequence: sequence)
        let written = data.withUnsafeBytes { pwrite(descriptor, $0.baseAddress, $0.count, 0) }
        guard written == data.count else { return }
        ftruncate(descriptor, off_t(data.count))
        notify_post("dev.paneflip.dockPayload.warp")
    }

    func land() { notify_post("dev.paneflip.dockPayload.land") }

    /// The payload's layout (`WarpHeader`, `WarpEntry`): 32-bit values, native-endian.
    static func encode(_ warps: ArraySlice<WindowWarp>, sequence: UInt32) -> Data {
        var data = Data()
        func put<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        put(sequence)
        put(UInt32(warps.count))
        for warp in warps {
            put(UInt32(warp.window))
            for value in [warp.size.width, warp.size.height, warp.target.minX, warp.target.minY, warp.target.width, warp.target.height,
                          warp.clip.minX, warp.clip.minY, warp.clip.width, warp.clip.height] { put(Float(value)) }
                    }
        put(sequence)
        put(UInt32(warps.count))
        return data
    }
}
