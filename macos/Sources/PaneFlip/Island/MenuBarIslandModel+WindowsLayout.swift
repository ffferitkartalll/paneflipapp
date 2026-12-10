import AppKit
import Foundation
import Observation
import SwiftUI
import PaneFlipCore

extension MenuBarIslandModel {
    /// The gap between the picture and what stands under it.
    var windowsGap: CGFloat { barHeight / 2 }
    /// The room at the sides and at the foot of the open island (the one between the title of a card and the foot), and the same room above the buttons of the top row, between them, and between that row and the picture.
    var sideRoom: CGFloat { windowsGap }
    /// The row of buttons at the top of the open island: as tall as its buttons and the room above and below them.
    var topHeight: CGFloat { hasButtonRow ? Self.cornerHeight + 2 * sideRoom : sideRoom }
    /// The island that is opened to choose the zone a window is sent to (with the shortcut, or by dragging the window onto it) shows no buttons. Where the display has no
    /// notch it has no row for them either, only the room above the picture; with a notch the row stays, empty.
    var showsButtons: Bool { !choosing }
    var hasButtonRow: Bool { !choosing || notchWidth > 0 }
    /// Where the picture of the zones ends when the island is at rest, from the top.
    var restBottom: CGFloat { barHeight - MenuBarIslandView.margin }
    /// The room under the picture: as wide as the picture.
    var cardsFit: CGFloat { glyph.size.width * openZoom }

    /// The room the island is as wide as: the picture and the room beside it.
    var windowsSpan: CGFloat { cardsFit + 2 * sideRoom }

    /// The zoom of the open island: `MenuBarIslandView.hoverZoom`, or less when the picture would not fit the display.
    func fitZoom(toDisplayWidth width: CGFloat) -> CGFloat { max(1, min(MenuBarIslandView.hoverZoom, (width - 2 * sideRoom) / max(glyph.size.width, 1))) }
    /// The note under the picture that says a zone is being chosen for a window, in the type of the date and the time of the menu bar; it goes on to
    /// another line when it does not fit the width of the room, and the island is as tall as its lines.
    var pickingNote: String { String(localized: "Window placement shortcut is active") }
    static var pickingNoteFont: NSFont { NSFont.menuBarFont(ofSize: 0) }
    var pickingNoteHeight: CGFloat { pickedID != nil ? noteHeight : 0 }
    private var noteHeight: CGFloat {
        let box = CGSize(width: max(cardsFit, 1), height: .greatestFiniteMagnitude)
        return ceil(NSString(string: pickingNote).boundingRect(with: box, options: .usesLineFragmentOrigin, attributes: [.font: Self.pickingNoteFont]).height)
    }

    /// The buttons of the open island, in the row above the picture: a symbol and the words (the symbols alone, all of them, when the row with the words is wider than the picture's), two at its left edge and two at its right one.
    static let cornerHeight: CGFloat = 28, cornerPadding: CGFloat = 14, cornerSymbol: CGFloat = 17, cornerSymbolGap: CGFloat = 6
    var cornerGap: CGFloat { sideRoom }
    var cornerButtonsOpacity: CGFloat { expanded && showsButtons ? contentOpacity : 0 }
    var cornerShowsTitles: Bool { cornerRowWidth(titled: true) <= windowsSpan }
    func cornerButtonWidth(_ action: IslandCornerAction) -> CGFloat { cornerButtonWidth(action, titled: cornerShowsTitles) }
    private func cornerButtonWidth(_ action: IslandCornerAction, titled: Bool) -> CGFloat {
        let words = titled ? Self.cornerSymbolGap + ceil(NSString(string: action.title).size(withAttributes: [.font: Self.noticeFont]).width) : 0
        return words + Self.cornerSymbol + 2 * Self.cornerPadding
    }
    /// The width of the buttons on one side of the row, with the gaps between them.
    private func cornerGroupWidth(onLeft: Bool, titled: Bool) -> CGFloat {
        let group = IslandCornerAction.allCases.filter { $0.isOnLeft == onLeft }
        return group.reduce(0) { $0 + cornerButtonWidth($1, titled: titled) } + CGFloat(group.count - 1) * cornerGap
    }
    /// The width the row of buttons needs, with the room at its sides: without a notch the two groups are one gap apart, as the buttons of a group are. With a notch the notch lies between the two groups, the room from it to each as large as that round
    /// the island, and the groups are as wide on both sides of the middle (the notch is in the middle of the island).
    var cornerRowWidth: CGFloat { cornerRowWidth(titled: cornerShowsTitles) }
    private func cornerRowWidth(titled: Bool) -> CGFloat {
        let left = cornerGroupWidth(onLeft: true, titled: titled), right = cornerGroupWidth(onLeft: false, titled: titled)
        let inside = notchWidth > 0 ? 2 * max(left, right) + notchWidth + 2 * sideRoom : left + right + cornerGap
        return inside + 2 * sideRoom
    }
    /// The middle of a button, from the middle of the island's top edge: x to the right, y down. The left ones begin at the island's left room, the right ones
    /// end at its right room.
    func cornerButtonCentre(_ action: IslandCornerAction) -> CGPoint {
        let same = IslandCornerAction.allCases.filter { $0.isOnLeft == action.isOnLeft }
        let at = same.firstIndex(of: action) ?? 0
        let before = same[..<at].reduce(CGFloat(0)) { $0 + cornerButtonWidth($1) + cornerGap }
        let after = same[(at + 1)...].reduce(CGFloat(0)) { $0 + cornerButtonWidth($1) + cornerGap }
        let half = openSize.width / 2 - sideRoom, width = cornerButtonWidth(action)
        return CGPoint(x: action.isOnLeft ? -half + before + width / 2 : half - after - width / 2, y: topHeight / 2)
    }

    /// The line of the notice: its text, the button that undoes it and the one that closes it (a square with only an icon).
    static var noticeFont: NSFont { NSFont.menuBarFont(ofSize: 0) }
    static let noticeGap: CGFloat = 8, noticeButtonPadding = cornerPadding, noticeButtonHeight = cornerHeight, noticeRadius = cornerHeight / 2
    var noticeButtonTitle: String { noticeEditing ? String(localized: "Done") : String(localized: "Undo") }
    var noticeButtonWidth: CGFloat { ceil(NSString(string: noticeButtonTitle).size(withAttributes: [.font: Self.noticeFont]).width) + 2 * Self.noticeButtonPadding }
    /// The room the text has at most: the display less the side room and the two buttons.
    private var noticeTextRoom: CGFloat { max(displayWidth - 2 * windowsGap - Self.noticeGap - noticeButtonWidth - noticeCloseWidth, 1) }
    var noticeTextWidth: CGFloat {
        guard let notice else { return 0 }
        // The name is in bold: each run is measured in its own type.
        let bold = NSFontManager.shared.convert(Self.noticeFont, toHaveTrait: .boldFontMask)
        let width = notice.runs.reduce(CGFloat(0)) { sum, run in
            let font = run.inlinePresentationIntent == .stronglyEmphasized ? bold : Self.noticeFont
            return sum + NSString(string: String(notice[run.range].characters)).size(withAttributes: [.font: font]).width
        }
        return min(ceil(width), noticeTextRoom)
    }
    /// The line of a notice: `format` with the name of the window in bold and the zone's number.
    static func notice(_ format: String, name: String, number: String) -> AttributedString {
        let mark = "\u{1}", text = String(format: format, mark, number)
        guard let at = text.range(of: mark) else { return AttributedString(text) }
        let line = AttributedString(String(text[..<at.lowerBound]))
        var bold = AttributedString(name)
        bold.inlinePresentationIntent = .stronglyEmphasized
        return line + bold + AttributedString(String(text[at.upperBound...]))
    }
    /// The room the close button takes, with the gap before it.
    var noticeCloseWidth: CGFloat { noticeCloses ? Self.noticeButtonHeight + Self.noticeGap : 0 }
    /// The second line, while the editing notice has one: the zone edge that was moved and the button that undoes it.
    var hasEditUndo: Bool { notice != nil && noticeEditing && noticeUndo }
    static var editUndoText: String { String(localized: "The zone edge was moved.") }
    static var editUndoButtonWidth: CGFloat { ceil(NSString(string: String(localized: "Undo")).size(withAttributes: [.font: noticeFont]).width) + 2 * noticeButtonPadding }
    var editUndoTextWidth: CGFloat { ceil(NSString(string: Self.editUndoText).size(withAttributes: [.font: Self.noticeFont]).width) }
    var noticeEditUndoWidth: CGFloat { hasEditUndo ? editUndoTextWidth + Self.noticeGap + Self.editUndoButtonWidth : 0 }
    /// Where the second line begins, from the top of the island.
    var noticeEditUndoTop: CGFloat { noticeTop + Self.noticeButtonHeight + windowsGap }
    /// The height of the lines of the notice together.
    var noticeBlockHeight: CGFloat { hasEditUndo ? 2 * Self.noticeButtonHeight + windowsGap : Self.noticeButtonHeight }
    var noticeRowWidth: CGFloat { noticeTextWidth + Self.noticeGap + noticeButtonWidth + noticeCloseWidth }

    /// The open island: as wide as the picture and the room round it, as tall as the picture, the room round it.
    var openSize: CGSize {
        if pictureOnly { return CGSize(width: glyph.size.width + notchWidth + 2 * MenuBarIslandView.margin, height: barHeight) }
        guard notice != nil else { return plainOpenSize }
        // A notice: with the pointer away the picture stays as it is at rest and the island holds one line under it, no wider than the closed island unless the line needs
        // more; with the pointer on the island it is the open island with the line at its foot.
        let line = max(noticeRowWidth, noticeEditUndoWidth) + 2 * windowsGap, height = noticeTop + noticeBlockHeight + windowsGap
        guard expanded else { return CGSize(width: noticeOnly ? line : max(line, glyph.size.width + notchWidth + 2 * MenuBarIslandView.margin), height: height) }
        return CGSize(width: max(plainOpenSize.width, line), height: height + (pickingNoteHeight > 0 ? pickingNoteHeight + windowsGap : 0))
    }

    /// Where the line of the notice begins, from the top of the island: under the bar, or, with the island open, under the picture of the zones.
    var noticeTop: CGFloat { expanded ? topHeight + glyph.size.height * openZoom + windowsGap : (noticeOnly ? windowsGap : restBottom + windowsGap) }

    private var plainOpenSize: CGSize {
        let width = windowsSpan
        return CGSize(width: max(width, cornerRowWidth), height: openHeight(picture: glyph.size.height * openZoom, windows: pickingNoteHeight))
    }

    /// The tallest the open island gets, with the largest zone chosen: the panel it grows in is as tall as that.
    var tallestOpenHeight: CGFloat {
        openHeight(picture: glyph.size.height * openZoom, windows: noteHeight)
            + 2 * Self.noticeButtonHeight + 2 * windowsGap   // the lines of a notice at the foot
    }

    private func openHeight(picture: CGFloat, windows rowHeight: CGFloat) -> CGFloat { topHeight + picture + (rowHeight > 0 ? windowsGap + rowHeight + windowsGap : sideRoom) }
}
