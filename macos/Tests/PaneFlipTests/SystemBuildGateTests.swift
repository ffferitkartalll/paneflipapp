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
