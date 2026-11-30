import SwiftUI

extension CardEdgePicture {
    /// The edge and the shadow round a rectangle of `size`, as a view of that size plus `margin` on every side (centred on it).
    func view(around size: CGSize) -> some View {
        let side = margin + self.size.width / 2 - 0.5, end = margin + self.size.height / 2 - 0.5
        return Image(decorative: image, scale: scale)
            .resizable(capInsets: EdgeInsets(top: end, leading: side, bottom: end, trailing: side), resizingMode: .stretch)
            .frame(width: size.width + 2 * margin, height: size.height + 2 * margin)
            .allowsHitTesting(false)
    }
}
