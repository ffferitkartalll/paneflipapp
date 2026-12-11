import SwiftUI

/// What the notice shows (see `WindowNotices`): the line, the time left, and which buttons it has.
@Observable
final class NoticeModel {
    var text: AttributedString?
    /// How much of the time of the notice is left (1 to 0): the ring round its close button, or, with none, round its Undo button.
    var left: CGFloat = 1
    /// The notice has a close button (and the ring runs round that); else the ring runs round the Undo button.
    var closes = true
    /// The notice is the one that tells the editing of the zones' edges is on: it stays until that is over, and its button (Done) ends that.
    var editing = false
    /// Under the editing notice a second line says that a zone edge was moved, with a button that undoes it.
    var canRevert = false
    /// The room the line has at most: the width of the area it stands in less its margins.
    var maxWidth: CGFloat = 600

    var buttonTitle: String { editing ? String(localized: "Done") : String(localized: "Undo") }
    var hasRevert: Bool { text != nil && editing && canRevert }

    /// The line of a notice: `format` with the name of the window in bold and the zone's number.
    static func line(_ format: String, name: String, number: String) -> AttributedString {
        let mark = "\u{1}", text = String(format: format, mark, number)
        guard let at = text.range(of: mark) else { return AttributedString(text) }
        let line = AttributedString(String(text[..<at.lowerBound]))
        var bold = AttributedString(name)
        bold.inlinePresentationIntent = .stronglyEmphasized
        return line + bold + AttributedString(String(text[at.upperBound...]))
    }
}
