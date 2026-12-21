import Foundation

/// One item of the menu file the app writes: "code<TAB>title", a submenu's line starting with ">", one space of indent per level, "*" before a code for the ticked item;
/// a line of its own, "-", is a separator.
struct DockMenuEntry {
    let title: String
    let code: Int
    let marked: Bool
    let isSeparator: Bool
    let children: [DockMenuEntry]

    /// The file's items; an empty list for no text or no item in it.
    static func items(_ text: String) -> [DockMenuEntry] {
        var lines: [(depth: Int, marked: Bool, separator: Bool, code: Int, title: String)] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            var body = line[...]
            var depth = 0
            while body.first == " " { depth += 1; body = body.dropFirst() }
            var marked = false
            if body.first == ">" { body = body.dropFirst() }
            if body.first == "*" { marked = true; body = body.dropFirst() }
            if body == "-" { lines.append((depth, false, true, 0, "")); continue }
            guard let tab = body.firstIndex(of: "\t"), let code = Int(body[..<tab]) else { continue }
            lines.append((depth, marked, false, code, String(body[body.index(after: tab)...])))
        }
        // A line one level in is the submenu of the item before it.
        func build(_ index: inout Int, depth: Int) -> [DockMenuEntry] {
            var entries: [DockMenuEntry] = []
            while index < lines.count && lines[index].depth == depth {
                let line = lines[index]
                index += 1
                let children = index < lines.count && lines[index].depth > depth ? build(&index, depth: depth + 1) : []
                entries.append(DockMenuEntry(title: line.title, code: line.code, marked: line.marked, isSeparator: line.separator, children: children))
            }
            return entries
        }
        var index = 0
        return build(&index, depth: 0)
    }
}
