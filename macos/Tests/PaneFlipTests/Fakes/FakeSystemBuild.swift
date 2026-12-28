struct FakeSystemBuild: SystemBuildReading {
    let known: Bool
    func isKnown() -> Bool { known }
}
