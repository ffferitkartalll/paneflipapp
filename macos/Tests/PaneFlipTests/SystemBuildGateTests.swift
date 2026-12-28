import XCTest

final class SystemBuildGateTests: XCTestCase {
    func testAnUnknownMacOSKeepsTheGateClosed() {
        let checker = SystemPermissions(integrity: FakeSystemIntegrity(), build: FakeSystemBuild(known: false))

        XCTAssertFalse(checker.isGranted(.macOSVersion))
        XCTAssertTrue(checker.isGranted(.systemIntegrity))
        XCTAssertFalse(PermissionsModel(checker: checker).allGranted)
    }

    func testAKnownMacOSPasses() {
        XCTAssertTrue(SystemPermissions(integrity: FakeSystemIntegrity(), build: FakeSystemBuild(known: true)).isGranted(.macOSVersion))
    }

    func testEitherBinaryBeingAnotherOneIsUnknown() {
        XCTAssertNotNil(MachOSystemBuild.uuid(of: "/bin/ls"))
        XCTAssertFalse(MachOSystemBuild(dock: "/bin/ls").isKnown())
        XCTAssertFalse(MachOSystemBuild(windowManager: "/bin/ls").isKnown())
        XCTAssertFalse(MachOSystemBuild(dock: "/no/such/file").isKnown())
    }

    func testAMissingFunctionIsUnknown() {
        XCTAssertFalse(MachOSystemBuild(functions: ["SLSNoSuchFunction"]).isKnown())
    }

    /// Every private function looked up by name is one the gate looks for.
    func testTheGateKnowsEveryFunctionLookedUp() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources").standardizedFileURL
        let known = Set(MachOSystemBuild().functions)
        let lookup = try NSRegularExpression(pattern: #"(?:dlsym\([^"\n]*|symbol\()"((?:_?SL|MT|CGS|CoreDock|NX)\w+)""#)
        var found = 0
        for folder in ["PaneFlip", "PaneFlipDockPayload"] {
            for case let file as URL in try XCTUnwrap(FileManager.default.enumerator(at: sources.appendingPathComponent(folder), includingPropertiesForKeys: nil))
            where ["swift", "m", "h"].contains(file.pathExtension) {
                let text = try String(contentsOf: file, encoding: .utf8)
                for match in lookup.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                    let name = try String(text[XCTUnwrap(Range(match.range(at: 1), in: text))])
                    XCTAssertTrue(known.contains(name), "\(name) in \(file.lastPathComponent)")
                    found += 1
                }
            }
        }
        XCTAssertGreaterThan(found, 0)
    }

    /// The gate and the payload read one table; a row with an address missing would leave a part of the app off without a word.
    func testEveryKnownDockIsComplete() {
        withUnsafeBytes(of: knownDocks) { bytes in
            for dock in bytes.bindMemory(to: KnownDock.self) {
                XCTAssertTrue(withUnsafeBytes(of: dock.uuid) { DockUUIDIsKnown($0.bindMemory(to: UInt8.self).baseAddress) })
                for address in [dock.bar, dock.globals, dock.writeGate, dock.outsideDrag] { XCTAssertNotEqual(address, 0) }
            }
        }
    }
}
