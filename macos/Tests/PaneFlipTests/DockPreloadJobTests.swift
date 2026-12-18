import XCTest

final class DockPreloadJobTests: XCTestCase {
    func testTheJobIsTheSystemsWithThePreloadBesideIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let library = folder.appendingPathComponent("preload.dylib")
        try Data("x".utf8).write(to: library)
        let job = DockPreloadJob(library: library, directory: folder.appendingPathComponent("Dock"))
        let written = try XCTUnwrap(NSDictionary(contentsOf: try job.write()))
        let system = try XCTUnwrap(NSDictionary(contentsOf: DockPreloadJob.system))
        XCTAssertEqual(written["Label"] as? String, system["Label"] as? String)
        XCTAssertEqual(written.count, system.count + 1)
        let inserted = try XCTUnwrap((written["EnvironmentVariables"] as? [String: String])?["DYLD_INSERT_LIBRARIES"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: inserted))
    }
}
