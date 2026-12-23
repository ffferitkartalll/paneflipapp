import CoreGraphics

/// Marks numbered from 900 on, two a display.
final class FakeDisplayMarks: DisplayMarking {
    private(set) var marked: [CGRect] = []

    func mark(_ displays: [CGRect]) -> [[CGWindowID]] {
        marked = displays
        return displays.indices.map { [900 + CGWindowID($0 * 2), 901 + CGWindowID($0 * 2)] }
    }

    func clear() { marked = [] }
}
