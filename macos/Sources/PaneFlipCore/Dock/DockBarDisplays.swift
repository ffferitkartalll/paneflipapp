/// The displays that have a Dock bar of their own beside the Dock's, as the Dock payload's file says them: the Dock's process identifier, then one display UUID a line.
public enum DockBarDisplays {
    /// Nothing when the file was left by another Dock than the one that runs.
    public static func parse(_ text: String, dockProcess: Int32) -> Set<String> {
        let lines = text.split(separator: "\n").map(String.init)
        guard let first = lines.first, Int32(first) == dockProcess else { return [] }
        return Set(lines.dropFirst())
    }
}
