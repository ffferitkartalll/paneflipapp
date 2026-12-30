import Foundation

/// The layout editor's buttons, in the order the Dock shows them.
enum EditorTool: Int, CaseIterable, Identifiable {
    case close, undo, redo, layouts, grid, spacing, reset, info, addLeading, addTrailing, removeScreen, apply

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .close: String(localized: "Close")
        case .undo: String(localized: "Undo")
        case .redo: String(localized: "Redo")
        case .layouts: String(localized: "Layouts")
        case .grid: String(localized: "Grid")
        case .spacing: String(localized: "Spacing")
        case .reset: String(localized: "Reset")
        case .info: String(localized: "Info")
        case .addLeading: String(localized: "Add a screen on the left")
        case .addTrailing: String(localized: "Add a screen on the right")
        case .removeScreen: String(localized: "Remove screen")
        case .apply: String(localized: "Apply")
        }
    }

    var symbol: String {
        switch self {
        case .close: "xmark"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .layouts: "square.grid.2x2"
        case .grid: "square.grid.3x3"
        case .spacing: "slider.horizontal.3"
        case .reset: "arrow.counterclockwise"
        case .info: "info.circle"
        case .addLeading: "arrow.left.to.line"
        case .addTrailing: "arrow.right.to.line"
        case .removeScreen: "trash"
        case .apply: "checkmark"
        }
    }
}
