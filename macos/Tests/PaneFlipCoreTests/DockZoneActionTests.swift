import Testing
@testable import PaneFlipCore

struct DockZoneActionTests {
    @Test func eachKindReadsFromItsLine() {
        #expect(DockZoneAction(text: "add com.example.a 3") == DockZoneAction(kind: .add, bundleID: "com.example.a", zone: 3))
        #expect(DockZoneAction(text: "remove com.example.a 2") == DockZoneAction(kind: .remove, bundleID: "com.example.a", zone: 2))
        #expect(DockZoneAction(text: "send com.example.a 1 4") == DockZoneAction(kind: .send, bundleID: "com.example.a", zone: 1, target: 4))
    }

    @Test func textIsTheLineAgain() {
        for action in [DockZoneAction(kind: .add, bundleID: "a", zone: 1), DockZoneAction(kind: .remove, bundleID: "b", zone: 2),
                       DockZoneAction(kind: .send, bundleID: "c", zone: 1, target: 2)] {
            #expect(DockZoneAction(text: action.text) == action)
        }
    }

    @Test func aLineThatMakesNoSenseIsNone() {
        for text in ["", "add", "add a", "add a x", "add a 0", "send a 1", "send a 1 1", "send a 1 0", "move a 1", "add a 1 2"] {
            #expect(DockZoneAction(text: text) == nil)
        }
    }
}
