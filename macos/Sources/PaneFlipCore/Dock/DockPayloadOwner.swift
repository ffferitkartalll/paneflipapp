import Foundation

/// The process whose windows the Dock payload works on, as the payload's owner file says it: the process identifier and the executable it runs.
/// The payload reads the file again and again, and works only while that process runs and still runs that executable, so a reused process identifier is harmless.
public struct DockPayloadOwner: Equatable {
    public let processIdentifier: Int32
    public let executable: String

    public init(processIdentifier: Int32, executable: String) {
        self.processIdentifier = processIdentifier
        self.executable = executable
    }

    /// The owner file's text: the process identifier, then the executable's path, one per line.
    public var text: String {
        "\(processIdentifier)\n\(executable)\n"
    }

    /// Reads an owner file's text; nil when it is not a process identifier and a path.
    public init?(text: String) {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        while lines.last?.isEmpty == true { lines.removeLast() }
        guard lines.count == 2, let processIdentifier = Int32(lines[0]), processIdentifier > 0, !lines[1].isEmpty else { return nil }
        self.init(processIdentifier: processIdentifier, executable: String(lines[1]))
    }
}
