/// Says whether the payload went in, and counts the tries.
final class FakeDockPayloadInstaller: DockPayloadInstalling {
    var result = true
    var current = true
    private(set) var installs = 0

    func install() -> Bool {
        installs += 1
        return result
    }

    func isCurrentInDock() -> Bool { current }
}
