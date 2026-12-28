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
                for address in [dock.bar, dock.globals, dock.outsideDrag] { XCTAssertNotEqual(address, 0) }
            }
        }
    }

    /// From macOS 27 on (the Docks with a write gate) a macOS runs only with both of its binaries known, so each Dock comes with its WindowManager.
    func testEveryKnownDockHasItsWindowManager() {
        XCTAssertEqual(withUnsafeBytes(of: knownDocks) { $0.bindMemory(to: KnownDock.self).filter { $0.writeGate != 0 }.count },
                       MemoryLayout.size(ofValue: windowManagerBuilds) / MemoryLayout<WindowManagerBuild>.stride)
    }

    /// The loader writes where a row says: an address left out would be the start of the binary.
    func testEveryKnownWindowManagerIsComplete() {
        withUnsafeBytes(of: windowManagerBuilds) { bytes in
            for build in bytes.bindMemory(to: WindowManagerBuild.self) {
                XCTAssertNotNil(withUnsafeBytes(of: build.uuid) { WindowManagerBuildWith($0.bindMemory(to: UInt8.self).baseAddress) })
                XCTAssertNotEqual(build.revealHelper == 0, build.revealType == 0, "one of the two ways to the byte")
                for case let (name?, value) in Mirror(reflecting: build).children where !["codes", "revealHelper", "revealType"].contains(name) {
                    if let address = value as? UInt32 { XCTAssertTrue(address != 0 && address % 4 == 0, name) }
                    guard let site = value as? WindowManagerSite else { continue }
                    XCTAssertTrue(site.at != 0 && site.at % 4 == 0 && site.words.0 != 0 && site.words.1 != 0 && site.words.2 != 0, name)
                }
            }
        }
    }
}
