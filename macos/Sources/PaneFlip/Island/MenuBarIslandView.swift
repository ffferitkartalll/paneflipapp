import AppKit
import PaneFlipCore
import SwiftUI

/// The island: a black shape hanging from the top edge, as tall as the menu bar, with the picture of the zones in it, in the middle of the screen. Every edge of
/// the island keeps the same margin around the picture. Where there is a notch the island is not shown at rest (the middle of the screen is the notch): it grows
/// out of the notch when the pointer comes.
struct MenuBarIslandView: View {
    static let margin: CGFloat = 4
    let model: MenuBarIslandModel
    @Environment(\.colorScheme) private var scheme

    /// How much larger the picture is with the pointer on the island.
    static let hoverZoom: CGFloat = 5

    /// One island that is always fixed to the top of the screen. With the pointer on it, the same black shape reaches down below the menu bar and the
    /// picture grows inside it. Every part is placed by hand, from the centre of the screen, so that all of them move with the same spring.
    var body: some View {
        let m = Self.margin, open = model.isLaidOpen, bar = model.barHeight, size = model.openSize
        let split = model.notchWidth > 0 && !open   // at a notch the closed island lies in two halves, one each side of it
        let gw = model.glyph.size.width * (open ? model.openZoom : 1), gh = model.glyph.size.height * (open ? model.openZoom : 1)
        // The shape: its left and right edge and its height. The picture: where it begins, and how far from the top.
        let left: CGFloat, right: CGFloat, glyphLeft: CGFloat, glyphTop: CGFloat, height: CGFloat
        if open {
            // The height of the menu bar again as room right, left and below.
            left = -size.width / 2; right = size.width / 2
            glyphLeft = -gw / 2; glyphTop = model.topHeight; height = size.height   // in the middle: the island is wider than it when no zone waits beyond the edges
        } else if split {
            left = -(gw / 2 + model.notchWidth / 2 + m); right = -left
            glyphLeft = -gw / 2; glyphTop = m; height = bar
        } else {
            left = -(gw / 2 + m); right = gw / 2 + m
            glyphLeft = -gw / 2; glyphTop = m; height = bar
        }
        let ink = model.ink(for: scheme)
        // Hanging from the top of the screen it is round at the bottom only; as a popover under the menu bar, all round.
        let top = model.popover ? IslandRim.radius : 0
        let outline = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: IslandRim.radius, bottomTrailingRadius: IslandRim.radius, topTrailingRadius: top)
        return ZStack(alignment: .top) {
            outline.fill(model.ground)
                .frame(width: right - left, height: height)
                .overlay(alignment: .top) {
                    // Part of the shape, so they grow with it: as far from its edges as the picture is, and they appear once it has nearly grown.
                    if open {
                        // No spacing of the row's own: it would stand on both sides of the spacer between the two groups, and they would be two gaps apart.
                        HStack(spacing: 0) {
                            ForEach(IslandCornerAction.allCases, id: \.self) { action in
                                // The symbol is fitted into a box by its own shape (a font size would centre the line of text, not the symbol).
                                HStack(spacing: MenuBarIslandModel.cornerSymbolGap) {
                                    Image(systemName: action.symbol).font(.system(size: 13))
                                        .frame(width: MenuBarIslandModel.cornerSymbol, height: MenuBarIslandModel.cornerSymbol)
                                    if model.cornerShowsTitles { Text(verbatim: action.title).font(Font(MenuBarIslandModel.buttonFont)).lineLimit(1) }
                                }
                                .foregroundStyle(ink.color())
                                .frame(width: model.cornerButtonWidth(action), height: MenuBarIslandModel.cornerHeight)
                                .background(Capsule().fill(ink.color(model.hoveredButton == .corner(action) ? 0.32 : 0.18)))
                                .animation(.easeOut(duration: 0.1), value: model.hoveredButton)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Text(verbatim: action.title))
                                .padding(.leading, IslandCornerAction.allCases.first { $0.isOnLeft == action.isOnLeft } == action ? 0 : model.cornerGap)
                                // The two groups are one gap apart at least; with a notch, the notch and the room round it.
                                if action == .gridView { Spacer(minLength: model.notchWidth > 0 ? model.notchWidth + 2 * model.sideRoom : model.cornerGap) }
                            }
                        }
                        .padding(.top, (model.topHeight - MenuBarIslandModel.cornerHeight) / 2)
                        .padding(.horizontal, model.sideRoom)
                        .opacity(model.cornerButtonsOpacity)
                        .animation(.easeOut(duration: 0.1).delay(0.2), value: open)
                    }
                }
                // A faint rim (sides and bottom), so the island shows against a black window behind it.
                .overlay { IslandRim(closed: model.popover).stroke(ink.color(0.18), lineWidth: 1) }
                .clipShape(outline)
                .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                .offset(x: (left + right) / 2)
            if model.notchWidth > 0 {
                // At a notch the picture is cut in the middle, the halves apart by the notch's width while the island is closed (the left half ends at the
                // notch's left edge, the right half begins at its right edge, and the notch hides what is between); together once it is open.
                IslandGlyph(model: model, gap: open ? 0 : model.notchWidth).offset(x: 0, y: glyphTop)
            } else {
                IslandGlyph(model: model, gap: 0).offset(x: glyphLeft + px(model.glyph.size.width * model.zoom) / 2, y: glyphTop)
            }
            if open {
                if model.pickedID != nil {
                    Text(verbatim: model.pickingNote)
                        .font(Font(MenuBarIslandModel.pickingNoteFont))
                        .foregroundStyle(ink.color())
                        .multilineTextAlignment(.center)
                        .frame(width: model.cardsFit, height: model.pickingNoteHeight, alignment: .top)
                        .offset(x: 0, y: model.topHeight + gh + model.windowsGap)
                        .opacity(model.contentOpacity)
                }
            }
        }
        .animation(.easeOut(duration: 0.3), value: model.glyph.size)
        .overlay(alignment: .top) {
            // The arrow of the popover, in the room above it, under the menu bar icon (and no nearer a corner than the shape is round).
            if model.popover, let x = model.arrowX {
                let arrow = MenuBarIslandModel.arrowSize, reach = IslandRim.radius + arrow.width / 2
                ZStack {
                    IslandArrow().fill(model.ground)
                    IslandArrow(edgeOnly: true).stroke(ink.color(0.18), lineWidth: 1)
                }
                .frame(width: arrow.width, height: arrow.height)
                .offset(x: min(max(x, -size.width / 2 + reach), size.width / 2 - reach), y: -arrow.height)
            }
        }
        // It fades with whatever opens or closes it (the animation of that change); an animation of its own here would take the layout changes of the same update along.
        .opacity(model.isHidden ? 0 : 1)
        .padding(.top, model.arrowBand)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // A popover grows out of the menu bar icon and shrinks back into it: it is scaled about the tip of its arrow (the panel is as wide as the display).
        .scaleEffect(model.popoverScale, anchor: UnitPoint(x: 0.5 + (model.arrowX ?? 0) / max(model.displayWidth, 1), y: 0))
        .ignoresSafeArea()   // the panel lies under the notch: the safe area would push the island down
    }

    private func px(_ value: CGFloat) -> CGFloat { (value * model.scale).rounded() / model.scale }
}
