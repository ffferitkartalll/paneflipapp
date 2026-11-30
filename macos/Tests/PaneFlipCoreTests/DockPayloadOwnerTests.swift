import Testing
@testable import PaneFlipCore

struct DockPayloadOwnerTests {
    private let executable = "/Applications/PaneFlip.app/Contents/MacOS/PaneFlip"

    @Test func writtenOwnerReadsBack() {
        let owner = DockPayloadOwner(processIdentifier: 4242, executable: executable)
        #expect(DockPayloadOwner(text: owner.text) == owner)
    }

    @Test func theLastLineBreakIsNotNeeded() {
        let owner = DockPayloadOwner(text: "4242\n\(executable)")
        #expect(owner == DockPayloadOwner(processIdentifier: 4242, executable: executable))
    }

    @Test func aPathWithSpacesStaysWhole() {
        let path = "/Users/Someone/Applications/PaneFlip Debug.app/Contents/MacOS/PaneFlip Debug"
        #expect(DockPayloadOwner(text: "7\n\(path)")?.executable == path)
    }

    @Test func malformedTextIsNotAnOwner() {
        #expect(DockPayloadOwner(text: "") == nil)
        #expect(DockPayloadOwner(text: "4242") == nil)
        #expect(DockPayloadOwner(text: "4242\n") == nil)
        #expect(DockPayloadOwner(text: "\n\(executable)") == nil)
        #expect(DockPayloadOwner(text: "zero\n\(executable)") == nil)
        #expect(DockPayloadOwner(text: "0\n\(executable)") == nil)
        #expect(DockPayloadOwner(text: "-1\n\(executable)") == nil)
        #expect(DockPayloadOwner(text: "4242\n\(executable)\nanother line") == nil)
    }
}
