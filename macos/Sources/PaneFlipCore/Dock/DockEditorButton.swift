/// A button of the layout editor in the Dock: while the editor is open the bar of its display shows these and nothing else. The app writes them to the Dock folder and the payload draws them.
public struct DockEditorButton: Equatable {
    /// What the app is told when it is clicked (`DockZoneGroups.editorTool`).
    public let code: Int
    /// The system symbol it shows.
    public let symbol: String
    /// The name the Dock shows over it.
    public let title: String
    public let isEnabled: Bool

    public init(code: Int, symbol: String, title: String, isEnabled: Bool = true) {
        self.code = code
        self.symbol = symbol
        self.title = title
        self.isEnabled = isEnabled
    }

    /// A line like the Dock's own between two groups of buttons. Its code is told to nobody.
    public static func separator(_ code: Int) -> DockEditorButton { DockEditorButton(code: code, symbol: "|", title: "", isEnabled: false) }

    /// The file's text, which the payload reads: the display's UUID, then one line per button, "code enabled symbol title" (enabled is 0 or 1).
    public static func text(_ buttons: [DockEditorButton], display: String) -> String {
        "\(display)\n" + buttons.map { "\($0.code) \($0.isEnabled ? 1 : 0) \($0.symbol) \($0.title)\n" }.joined()
    }
}
