/// What a zone item of an app's Dock menu asks for, as the payload tells it: "add bundle zone", "remove bundle zone" or "send bundle from to" (the zones by their place).
public struct DockZoneAction: Equatable {
    public enum Kind: String, Equatable {
        case add, remove, send
    }

    public let kind: Kind
    public let bundleID: String
    /// The zone the app enters (add) or leaves (remove, send).
    public let zone: Int
    /// Send only: the zone it goes to; 0 otherwise.
    public let target: Int

    public init(kind: Kind, bundleID: String, zone: Int, target: Int = 0) {
        self.kind = kind
        self.bundleID = bundleID
        self.zone = zone
        self.target = target
    }

    public init?(text: String) {
        let words = text.split(separator: " ").map(String.init)
        guard let kind = Kind(rawValue: words.first ?? ""), words.count >= 2 else { return nil }
        bundleID = words[1]
        switch kind {
        case .add, .remove:
            guard words.count == 3, let zone = Int(words[2]), zone > 0 else { return nil }
            self.kind = kind
            self.zone = zone
            target = 0
        case .send:
            guard words.count == 4, let from = Int(words[2]), let to = Int(words[3]), from > 0, to > 0, from != to else { return nil }
            self.kind = kind
            zone = from
            target = to
        }
    }

    /// The file's line, which the payload writes.
    public var text: String {
        kind == .send ? "send \(bundleID) \(zone) \(target)" : "\(kind.rawValue) \(bundleID) \(zone)"
    }
}
