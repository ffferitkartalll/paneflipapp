import CoreGraphics

/// Where a window goes when the app is gone: its zone's frame in view. One line of what the app tells its watcher (`RestoreWatcher`).
struct WindowHome: Equatable {
    let pid: pid_t
    let window: CGWindowID
    let frame: CGRect

    var line: String { "\(pid) \(window) \(frame.minX) \(frame.minY) \(frame.width) \(frame.height)" }

    /// The homes of the last list that arrived whole in what the watcher read (each ends with the line `end`).
    static func lastList(in told: String) -> [WindowHome] {
        told.components(separatedBy: "end\n").dropLast().last?.split(separator: "\n").compactMap(WindowHome.init(line:)) ?? []
    }

    init(pid: pid_t, window: CGWindowID, frame: CGRect) {
        self.pid = pid
        self.window = window
        self.frame = frame
    }

    init?(line: Substring) {
        let words = line.split(separator: " ").compactMap { Double($0) }
        guard words.count == 6 else { return nil }
        self.init(pid: pid_t(words[0]), window: CGWindowID(words[1]), frame: CGRect(x: words[2], y: words[3], width: words[4], height: words[5]))
    }
}
