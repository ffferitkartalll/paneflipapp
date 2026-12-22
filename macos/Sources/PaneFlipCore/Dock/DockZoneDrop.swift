/// An app's icon dropped in the Dock's zone groups, as the payload tells it: "display from to bundleID after" (the zones by their place, 0 for the tiles without a zone, "-" for first in the group).
public struct DockZoneDrop: Equatable {
    public let display: String
    public let from: Int
    public let to: Int
    public let bundleID: String
    /// The app the icon stands after in its new group; nil: it stands first.
    public let after: String?

    public init?(text: String) {
        let words = text.split(separator: " ").map(String.init)
        guard words.count == 5, let from = Int(words[1]), let to = Int(words[2]) else { return nil }
        display = words[0]
        self.from = from
        self.to = to
        bundleID = words[3]
        after = words[4] == "-" ? nil : words[4]
    }
}
