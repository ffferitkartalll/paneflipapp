import SwiftUI

/// The notice: one line, the button that undoes (or, while the editing of zone edges is on, ends) it and, where the notice can be closed, a close button; the editing notice
/// has a second line with a button that undoes the last move of a zone edge. Drawn as the island is: a rim and a shadow, in the room the panel leaves round it.
struct NoticeView: View {
    let model: NoticeModel
    let undo: () -> Void
    let close: () -> Void
    let revert: () -> Void
    @State private var hovered: NoticeButton?

    /// The room round the notice for its shadow.
    static let shadowRoom: CGFloat = 20
    private static let height: CGFloat = 28
    private static let corner: CGFloat = 26

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        VStack(alignment: .trailing, spacing: 8) {
            if let text = model.text {
                HStack(spacing: 8) {
                    Text(text).lineLimit(1).truncationMode(.tail)
                    accent(.undo, title: model.buttonTitle, action: undo)
                        .overlay {
                            // The notice that cannot be closed: the ring runs round the button that undoes it.
                            if !model.closes && !model.editing {
                                ClockwiseRing(radius: Self.height / 2 - 1.5).inset(by: 1.5).trim(from: 1 - model.left, to: 1)
                                    .stroke(AppAccent.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            }
                        }
                    if model.closes {
                        Button(action: close) {
                            Image(systemName: "xmark").font(.system(size: 13))
                                .frame(width: Self.height, height: Self.height)
                                .background(Circle().fill(Color.primary.opacity(hovered == .close ? 0.32 : 0.18)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain).onHover { hovered = $0 ? .close : nil }
                        .overlay {
                            // From twelve o'clock, clockwise; the time that has passed is taken from the start, so the ring runs down clockwise.
                            Circle().inset(by: 1).trim(from: 1 - model.left, to: 1).rotation(.degrees(-90))
                                .stroke(AppAccent.color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        }
                    }
                }
                if model.hasRevert {
                    HStack(spacing: 8) {
                        Text("The zone edge was moved.").lineLimit(1)
                        accent(.revert, title: String(localized: "Undo"), action: revert)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: model.maxWidth)
        .fixedSize()
        .glassEffect(.regular, in: shape)
        .overlay { shape.stroke(Color.primary.opacity(0.18), lineWidth: 1) }
        .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
        .padding(Self.shadowRoom)
        .animation(.easeOut(duration: 0.1), value: hovered)
    }

    private func accent(_ button: NoticeButton, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title).foregroundStyle(AppAccent.ink)
                .padding(.horizontal, 14).frame(height: Self.height)
                .background(Capsule().fill(AppAccent.color).brightness(hovered == button ? 0.15 : 0))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).onHover { hovered = $0 ? button : nil }
    }
}
