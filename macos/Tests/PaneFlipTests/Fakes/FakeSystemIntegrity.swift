import PaneFlipCore

/// A Mac with the protection off and the boot argument set.
struct FakeSystemIntegrity: SystemIntegrityReading {
    func read() -> SystemIntegrity? { SystemIntegrity(config: .max) }
    func bootArguments() -> String? { "-arm64e_preview_abi" }
}
