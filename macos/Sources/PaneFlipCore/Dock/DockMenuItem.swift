/// An item of the menu a right click on the Dock's PaneFlip button shows: the Dock's own tile menu, filled with these.
/// The app writes them to the Dock folder and the payload builds the menu from them, so the menu bar's menu and the Dock's come from one list.
public struct DockMenuItem: Equatable {
    public let title: String
    /// What the app is told when the item is chosen (see `DockZoneGroups`).
    public let code: Int
    public let submenu: [DockMenuItem]
    /// Ticked in the Dock menu (the scene in use).
    public let isMarked: Bool
    public let isSeparator: Bool

    public init(title: String, code: Int, submenu: [DockMenuItem] = [], marked: Bool = false) {
        self.title = title
        self.code = code
        self.submenu = submenu
        self.isMarked = marked
        self.isSeparator = false
    }

    private init(separator: Bool) {
        self.title = ""
        self.code = 0
        self.submenu = []
        self.isMarked = false
        self.isSeparator = separator
    }

    /// A line between two groups of the Dock menu.
    public static let separator = DockMenuItem(separator: true)

    /// The file's text, which the payload reads: one line per item, "code<TAB>title"; a submenu's line starts with ">", a ticked item's code with "*",
    /// a separator is a line of its own ("-"), and a submenu's items follow, indented by one space per level.
    public static func text(_ items: [DockMenuItem]) -> String {
        items.map(\.line).joined()
    }

    private var line: String {
        isSeparator ? "-\n" : "\(submenu.isEmpty ? "" : ">")\(isMarked ? "*" : "")\(code)\t\(title)\n" + submenu.map { " " + $0.line }.joined()
    }
}
