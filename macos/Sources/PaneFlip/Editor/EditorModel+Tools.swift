import PaneFlipCore

extension EditorModel {
    /// The buttons as the Dock shows them now.
    var dockButtons: [DockEditorButton] {
        var buttons = EditorTool.allCases.filter { $0 != .removeScreen || editedArea != nil }.map {
            DockEditorButton(code: DockZoneGroups.editorTool - $0.rawValue, symbol: $0.symbol, title: $0.title, isEnabled: isEnabled($0))
        }
        // Close and Apply stand apart from the others.
        let free = DockZoneGroups.editorTool - EditorTool.allCases.count
        buttons.insert(.separator(free), at: 1)
        buttons.insert(.separator(free - 1), at: buttons.count - 1)
        return buttons
    }

    /// A button was clicked, or its key pressed. One that opens a popover closes it again when that is open.
    func press(_ tool: EditorTool) {
        let open = popover
        // The popover's own end comes after the button's work: a grid that was only looked at goes back before it.
        cancelGrid()
        popover = nil
        guard isEnabled(tool) else { return }
        switch tool {
        case .close: close()
        case .undo: undo()
        case .redo: redo()
        case .layouts, .grid, .spacing, .info: popover = open == tool ? nil : tool
        case .reset: reset()
        case .addLeading: addLeading()
        case .addTrailing: addTrailing()
        case .removeScreen: removeEditedArea()
        case .apply: apply()
        }
    }

    private func isEnabled(_ tool: EditorTool) -> Bool {
        switch tool {
        case .undo: canUndo
        case .redo: canRedo
        // A screen is added only where there is none beyond that edge: with the view at the outermost screen on that side.
        case .addLeading: canAddLeading
        case .addTrailing: canAddTrailing
        default: true
        }
    }
}
