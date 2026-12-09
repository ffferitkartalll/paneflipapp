/// Says whether the payload went in, and counts the tries.
final class FakeDockPayloadInstaller: DockPayloadInstalling {
    var result = true
    var current = true
    var zoneArea = true
    private(set) var zoneAreaInstalls = 0
    private(set) var installs = 0

    func install() -> Bool {
        installs += 1
        return result
    }

    func installZoneArea() -> Bool {
        zoneAreaInstalls += 1
        return zoneArea
    }

    func isCurrentInDock() -> Bool { current }
}
