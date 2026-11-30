import AppKit
import QuartzCore

/// The scroll's pictures, in one layer that moves as a whole, inside a clip layer cut off at the screen's usable area. The zones' own edges (`ZoneFrames`) go just above
/// the pictures and move with them, in the same transaction (`onBegin`, `onShift`, `onEnd`).
final class PanelScrollStage: ScrollStaging {
    private let screens: ScreenProviding
    private let panels: StagePanels
    private var clip: CALayer?
    private var strip: CALayer?
    private var layers: [CGWindowID: CALayer] = [:]
    private var visible = CGRect.zero
    /// The screen's panel while it stands among the windows, not above them.
    private var raised: NSPanel?
    /// The pictures of these front windows (where they stand, top-left origin) are on the screen (top-left origin) in this panel: the zones' edges go above it
    /// (`ZoneFrames.beginScroll`).
    var onBegin: ((_ fronts: [CGWindowID: CGRect], _ screen: CGRect, _ panel: Int) -> Void)?
    /// The pictures have moved this far since they were put on, in the transaction that moves them (`ZoneFrames.scroll(by:)`).
    var onShift: ((CGFloat) -> Void)?
    /// The pictures are gone (`ZoneFrames.endScroll`).
    var onEnd: (() -> Void)?
    /// How far the pictures have moved, for pictures that join later; the screen and the panel they are on.
    private var shift: CGFloat = 0
    private var shown: (screen: CGRect, panel: Int)?

    init(screens: ScreenProviding, panels: StagePanels) {
        self.screens = screens
        self.panels = panels
    }

    func begin(pictures: [ScrollPicture], over visible: CGRect, covered: @escaping () -> Void) {
        remove()
        let cocoa = screens.flip(visible)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: cocoa.midX, y: cocoa.midY)) }) else { return covered() }
        let panel = panels.panel(for: screen)
        guard let root = panel.contentView?.layer else { return covered() }
        // A window that is in no zone and stands in front of the zones' windows stays in front of the pictures too: the panel goes just above the front-most window it
        // covers, not above everything. Windows ordered later (a click on one) are not held.
        let pictured = Set(pictures.map(\.id))
        if let front = CGWindowNumbers.ids(.optionOnScreenOnly).first(where: pictured.contains) {
            panel.level = .normal
            panel.order(.above, relativeTo: Int(front))
            raised = panel
        }
        // Not faded in: the zones' edges go the moment these are on screen.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let clip = CALayer()
        clip.frame = cocoa.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        clip.masksToBounds = true
        let strip = CALayer()
        strip.frame = clip.bounds
        self.visible = visible
        self.strip = strip
        for item in pictures { add(item) }
        clip.addSublayer(strip)
        root.addSublayer(clip)
        self.clip = clip
        shift = 0
        shown = (screens.flip(screen.frame), panel.windowNumber)
        onBegin?(Dictionary(pictures.map { ($0.id, $0.picture.frame) }, uniquingKeysWith: { first, _ in first }), screens.flip(screen.frame), panel.windowNumber)
        CATransaction.commit()
        // A few frames for the window server to put the pictures on screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + PanelSlideStage.settle) { covered() }
    }

    /// A window whose picture was not there when the scroll began (it was out of sight and not photographed yet) gets its
    /// layer now.
    func update(pictures: [ScrollPicture]) {
        guard strip != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var joined: [CGWindowID: CGRect] = [:]
        for item in pictures {
            if let layer = layers[item.id] { layer.contents = item.picture.image } else { add(item); joined[item.id] = item.picture.frame }
        }
        // Their zones' edges join too, where the others are by now.
        if !joined.isEmpty, let shown {
            onBegin?(joined, shown.screen, shown.panel)
            onShift?(shift)
        }
        CATransaction.commit()
    }

    private func add(_ item: ScrollPicture) {
        let picture = item.picture
        let layer = CALayer()
        layer.contents = picture.image
        layer.contentsGravity = .resize
        layer.cornerRadius = picture.cornerRadius
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        // The layer's origin is bottom-left.
        layer.frame = CGRect(x: picture.frame.minX - visible.minX,
                             y: visible.height - (picture.frame.minY - visible.minY) - picture.frame.height,
                             width: picture.frame.width, height: picture.frame.height)
        strip?.addSublayer(layer)
        layers[item.id] = layer
    }

    func follow(shift: CGFloat) {
        guard let strip, let clip else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strip.position = CGPoint(x: clip.bounds.midX + shift, y: clip.bounds.midY)
        self.shift = shift
        onShift?(shift)
        CATransaction.commit()
    }

    /// Counts the finishes and the calls to keep the pictures: the end of a finish that was called off must not take them away.
    private var finishing = 0

    func finish(completion: @escaping () -> Void) {
        guard let clip else { return completion() }
        finishing += 1
        let mine = finishing
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, finishing == mine else { return }
            remove()
            completion()
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = PanelSlideStage.fade
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        clip.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    func keep() {
        finishing += 1
        clip?.removeAnimation(forKey: "fade")
    }

    private func remove() {
        if clip != nil { onEnd?() }
        shown = nil
        clip?.removeFromSuperlayer()
        raised?.level = StagePanels.level
        raised?.orderFrontRegardless()
        raised = nil
        clip = nil
        strip = nil
        layers = [:]
    }
}
