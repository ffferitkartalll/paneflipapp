import Testing
@testable import PaneFlipCore

struct DockBarDisplaysTests {
    @Test func theRunningDocksFileNamesItsDisplays() {
        #expect(DockBarDisplays.parse("42\nA\nB\n", dockProcess: 42) == ["A", "B"])
    }

    @Test func anotherDocksFileOrAnEmptyOneNamesNone() {
        #expect(DockBarDisplays.parse("41\nA\n", dockProcess: 42).isEmpty)
        #expect(DockBarDisplays.parse("", dockProcess: 42).isEmpty)
    }
}
