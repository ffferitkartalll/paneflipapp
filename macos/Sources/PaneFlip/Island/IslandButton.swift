/// A button of the open island the pointer can be over: it lights up while it is.
enum IslandButton: Hashable {
    case corner(IslandCornerAction), noticeUndo, noticeClose, noticeRevert
}
