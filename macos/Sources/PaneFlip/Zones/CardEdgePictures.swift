import AppKit
import SwiftUI

/// Draws the edge and the shadow of a card (`CardEdge`: the shadow of the card's ground, with the ground taken away, the dark line outside the edge, the light one inside it)
/// with Core Graphics, once for each radius (to a quarter point), pixel scale and appearance, and keeps them: the zones (`ZoneFrames`), the cards of the grids and the
/// pictures that slide stretch them at every step instead of blurring a shadow again.
final class CardEdgePictures: CardEdgePicturing {
    var onChange: (() -> Void)?
    private var pictures: [Key: CardEdgePicture] = [:]

    private struct Key: Hashable {
        let quarters: Int
        let scale: CGFloat
        let dark: Bool
    }

    init() {
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            // The appearance is read a moment after the notification.
            DispatchQueue.main.async {
                self?.pictures = [:]
                self?.onChange?()
            }
        }
    }

    func picture(radius: CGFloat, scale: CGFloat) -> CardEdgePicture? {
        let appearance = NSApp?.effectiveAppearance ?? NSAppearance(named: .aqua)!
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let key = Key(quarters: Int((max(radius, 0) * 4).rounded()), scale: scale, dark: dark)
        if let picture = pictures[key] { return picture }
        var made: CardEdgePicture?
        appearance.performAsCurrentDrawingAppearance { made = Self.draw(radius: CGFloat(key.quarters) / 4, scale: scale) }
        pictures[key] = made
        return made
    }

    private static func draw(radius: CGFloat, scale: CGFloat) -> CardEdgePicture? {
        let margin = CardEdge.margin
        let inner = 2 * radius + 3
        let size = CGSize(width: inner, height: inner)
        guard let image = render(radius: radius, size: size, margin: margin, scale: scale) else { return nil }
        return CardEdgePicture(image: image, scale: scale, margin: margin, size: size)
    }

    private static func render(radius: CGFloat, size: CGSize, margin: CGFloat, scale: CGFloat) -> CGImage? {
        let side = size.width + 2 * margin
        let pixels = Int((side * scale).rounded(.up))
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Top-left origin, as the views that draw the cards have it.
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: scale, y: -scale)
        let rect = CGRect(x: margin, y: margin, width: size.width, height: size.height)
        // The shapes the cards draw (`RoundedRectangle`, `strokeBorder` of 1 point).
        func shape(_ rect: CGRect, _ radius: CGFloat) -> CGPath { RoundedRectangle(cornerRadius: max(radius, 0)).path(in: rect).cgPath }
        context.saveGState()
        // The offset and the blur of a shadow are in pixels, not moved by the scale above; down on the screen is down in the pixels' own space.
        context.setShadow(offset: CGSize(width: 0, height: -CardEdge.shadowY * scale), blur: CardEdge.shadowRadius * scale, color: NSColor(CardEdge.shadow).cgColor)
        context.addPath(shape(rect, radius))
        context.setFillColor(NSColor.black.cgColor)
        context.fillPath()
        context.restoreGState()
        context.setBlendMode(.clear)
        context.addPath(shape(rect, radius))
        context.fillPath()
        context.setBlendMode(.normal)
        context.setLineWidth(1)
        context.setStrokeColor(NSColor(CardEdge.outer).cgColor)
        context.addPath(shape(rect.insetBy(dx: -0.5, dy: -0.5), radius + 0.5))
        context.strokePath()
        context.setLineWidth(1)
        context.setStrokeColor(NSColor(CardEdge.inner).cgColor)
        context.addPath(shape(rect.insetBy(dx: 0.5, dy: 0.5), radius - 0.5))
        context.strokePath()
        return context.makeImage()
    }
}
