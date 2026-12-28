import AppKit
import Foundation
import notify
import PaneFlipCore

/// Tells the Dock payload the zone groups, as `DockZoneExposer` tells it the zone: a file next to the owner file and a notification. The payload works only for the owner.
final class DockZoneGrouper: DockZoneGrouping {
    private let file: URL
    private let settingsFile: URL
    private let lightsFile: URL
    /// What was told last: the payload is told only when it changes.
    private var told: String?
    private var toldSettings: String?
    private var toldMenu: String?
    private var toldLights: String?

    var onDrop: ((DockZoneDrop) -> Void)?
    var onOpen: ((Int) -> Void)?
    var onZoneAction: ((DockZoneAction) -> Void)?
    private var token: Int32 = 0
    private var openToken: Int32 = 0
    private var actionToken: Int32 = 0

    init(folder: URL) {
        file = folder.appendingPathComponent("groups")
        settingsFile = folder.appendingPathComponent("settings")
        lightsFile = folder.appendingPathComponent("lights")
        // On the first launch nothing has made the folder yet.
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A file left open by an earlier run would hide PaneFlip's tile for good.
        toldSettings = "0\n"
        try? "0\n".write(to: settingsFile, atomically: true, encoding: .utf8)
        // The names the Dock shows over a zone's number, over the line after the groups and under a zone's icon dragged out of it: the payload has no strings of its own.
        try? String(localized: "Show the open windows in this zone").write(to: folder.appendingPathComponent("label"), atomically: true, encoding: .utf8)
        try? String(localized: "Show open windows in all zones").write(to: folder.appendingPathComponent("label-all"), atomically: true, encoding: .utf8)
        try? String(localized: "Send back to its zone").write(to: folder.appendingPathComponent("label-back"), atomically: true, encoding: .utf8)
        // The zone items of an app's Dock menu.
        try? String(localized: "Remove From Zone").write(to: folder.appendingPathComponent("label-remove"), atomically: true, encoding: .utf8)
        try? String(localized: "Send To Another Zone").write(to: folder.appendingPathComponent("label-send"), atomically: true, encoding: .utf8)
        try? String(localized: "Add To Zone").write(to: folder.appendingPathComponent("label-add"), atomically: true, encoding: .utf8)
        // The name and the icon of the PaneFlip button at the left end of a bar.
        try? String(localized: "PaneFlip").write(to: folder.appendingPathComponent("label-paneflip"), atomically: true, encoding: .utf8)
        Self.writeIcon(to: folder)
        // The names of a zone's button that shows and hides its apps that are not running.
        try? String(localized: "Show the closed apps in this zone").write(to: folder.appendingPathComponent("label-closed-show"), atomically: true, encoding: .utf8)
        try? String(localized: "Hide the closed apps in this zone").write(to: folder.appendingPathComponent("label-closed-hide"), atomically: true, encoding: .utf8)
        let dropFile = folder.appendingPathComponent("drop")
        notify_register_dispatch("dev.paneflip.dockPayload.drop", &token, .main) { [weak self] _ in
            guard let drop = (try? String(contentsOf: dropFile, encoding: .utf8)).flatMap(DockZoneDrop.init(text:)) else { return }
            self?.onDrop?(drop)
        }
        let openFile = folder.appendingPathComponent("open")
        notify_register_dispatch("dev.paneflip.dockPayload.open", &openToken, .main) { [weak self] _ in
            guard let place = (try? String(contentsOf: openFile, encoding: .utf8)).flatMap({ Int($0) }) else { return }
            self?.onOpen?(place)
        }
        let actionFile = folder.appendingPathComponent("zone-action")
        notify_register_dispatch("dev.paneflip.dockPayload.zoneAction", &actionToken, .main) { [weak self] _ in
            guard let action = (try? String(contentsOf: actionFile, encoding: .utf8)).flatMap(DockZoneAction.init(text:)) else { return }
            self?.onZoneAction?(action)
        }
    }

    /// The app's icon as a high-resolution template image, for the payload, which runs in the Dock and has none of the app's resources.
    private static func writeIcon(to folder: URL) {
        guard let icon = NSImage(named: "DockButtonIcon") else { return }
        let size = icon.size
        guard size.width > 0, size.height > 0 else { return }
        // The icon's own shape, its short side 256 pixels: the payload reads its width from the picture.
        let scale = 256 / min(size.width, size.height)
        let width = (size.width * scale).rounded(), height = (size.height * scale).rounded()
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height), bitsPerSample: 8, samplesPerPixel: 4,
                                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        icon.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        if let png = bitmap.representation(using: .png, properties: [:]) {
            try? png.write(to: folder.appendingPathComponent("icon"))
        }
    }

    deinit {
        notify_cancel(token)
        notify_cancel(openToken)
        notify_cancel(actionToken)
    }

    func arrange(_ entries: [DockZoneEntry]) {
        let text = DockZoneGroups.text(entries)
        guard text != told, (try? text.write(to: file, atomically: true, encoding: .utf8)) != nil else { return }
        told = text
        rearrange()
    }

    /// "1" while the Settings window is open, "0" after: the Dock's bars keep the PaneFlip button hovered meanwhile.
    func settings(open: Bool) {
        let text = open ? "1\n" : "0\n"
        guard text != toldSettings, (try? text.write(to: settingsFile, atomically: true, encoding: .utf8)) != nil else { return }
        toldSettings = text
        rearrange()
    }

    /// The items of the PaneFlip button's right-click menu: the payload reads them when it fills the Dock's own tile menu.
    func menu(_ items: [DockMenuItem]) {
        let text = DockMenuItem.text(items)
        guard text != toldMenu, (try? text.write(to: file.deletingLastPathComponent().appendingPathComponent("menu"), atomically: true, encoding: .utf8)) != nil else { return }
        toldMenu = text
    }

    /// The zone groups' lights: the payload only re-dresses its bands, so this has a word of its own, not `rearrange`.
    func lights(_ lights: DockZoneLights) {
        let text = lights.text
        guard text != toldLights, (try? text.write(to: lightsFile, atomically: true, encoding: .utf8)) != nil else { return }
        toldLights = text
        notify_post("dev.paneflip.dockPayload.lights")
    }

    func rearrange() { notify_post("dev.paneflip.dockPayload.groups") }
}
