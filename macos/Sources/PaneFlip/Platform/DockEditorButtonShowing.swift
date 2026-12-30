import PaneFlipCore

/// Where the layout editor's buttons are shown: in the Dock of the display it is on, alone, until `clear`.
protocol DockEditorButtonShowing {
    func show(_ buttons: [DockEditorButton], on display: String)
    func clear()
}
