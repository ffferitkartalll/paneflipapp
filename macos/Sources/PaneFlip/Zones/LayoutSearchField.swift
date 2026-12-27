import AppKit
import SwiftUI

/// The system's search field, on the text of `LayoutGridSearch`.
struct LayoutSearchField: NSViewRepresentable {
    let search: LayoutGridSearch

    func makeCoordinator() -> Coordinator { Coordinator(search: search) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = String(localized: "Search windows")
        field.delegate = context.coordinator
        // The button that clears the field ends the search too: the field lets the keys go.
        let button = (field.cell as? NSSearchFieldCell)?.cancelButtonCell
        button?.target = context.coordinator
        button?.action = #selector(Coordinator.clear)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != search.query { field.stringValue = search.query }
        guard context.coordinator.focusToken != search.focusToken else { return }
        context.coordinator.focusToken = search.focusToken
        guard field.currentEditor() == nil else { return }
        field.window?.makeFirstResponder(field)
        // Typing goes on at the end, it does not replace the text.
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
    }
}
