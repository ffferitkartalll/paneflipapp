import CoreGraphics

/// Where the cards are drawn, as the window server has it.
extension ZoneCardPointing {
    /// Only the cards in sight: the layout's Mission Control lays those of the screens beyond the edges out of it.
    func frames(of windows: [CGWindowID]) -> [CGWindowID: CGRect] {
        WarpScrollStage.frames(of: windows).filter { frame in
            var count: UInt32 = 0
            return CGGetDisplaysWithPoint(CGPoint(x: frame.value.midX, y: frame.value.midY), 0, nil, &count) == .success && count > 0
        }
    }

    func rects(of windows: [CGWindowID]) -> [CGWindowID: CGRect] { WarpScrollStage.frames(of: windows) }

    func sizes(of windows: [CGWindowID]) -> [CGWindowID: CGSize] { WarpScrollStage.frames(of: windows).mapValues(\.size) }

    /// The windows on the screens that `owner` has at `layer`.
    func systemWindows(of owner: String, layer: Int) -> [CGWindowID: CGRect] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.reduce(into: [:]) { windows, info in
            guard info[kCGWindowOwnerName as String] as? String == owner, info[kCGWindowLayer as String] as? Int == layer,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds),
                  let window = info[kCGWindowNumber as String] as? CGWindowID else { return }
            windows[window] = rect
        }
    }
}
