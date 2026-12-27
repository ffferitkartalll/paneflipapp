import AppKit

extension LayoutSearchField {
    /// Tells the search what was typed and when its button was pressed.
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        private let search: LayoutGridSearch
        /// The last request for the keys the field has answered.
        var focusToken: Int

        init(search: LayoutGridSearch) {
            self.search = search
            focusToken = search.focusToken
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            search.query = field.stringValue
            search.onChange()
        }

        @objc func clear() { search.onClear() }
    }
}
