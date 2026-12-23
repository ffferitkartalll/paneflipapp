/// A key that works while a zone is being chosen for a window, in the zone's Mission Control: the arrow keys move the choice, Return
/// confirms it, Escape cancels.
public enum PlacementKey: Equatable {
    case move(ZoneDirection)
    case confirm, cancel

    public init?(keyCode: Int) {
        switch keyCode {
        case 123: self = .move(.left)
        case 124: self = .move(.right)
        case 125: self = .move(.down)
        case 126: self = .move(.up)
        case 36, 76: self = .confirm   // Return and the keypad's Enter
        case 53: self = .cancel
        default: return nil
        }
    }
}
