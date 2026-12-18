import Foundation

/// The Dock's launchd job with the preload added: a Dock started from it reads PaneFlip's lists and never the user's. The job is the system's own file
/// with one environment variable, loaded in place of it until the app is gone (`RestoreWatcher` loads the system's) or the user logs out.
struct DockPreloadJob {
    static let system = URL(fileURLWithPath: "/System/Library/LaunchAgents/com.apple.Dock.plist")
    /// The preload inside the app.
    let library: URL
    let directory: URL
    var template = DockPreloadJob.system

    /// Writes the job and returns it. The preload is copied beside it: a Dock whose library is missing does not start.
    func write() throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let copy = directory.appendingPathComponent(library.lastPathComponent)
        // Replaced, not written over: a running Dock holds the old file.
        try Data(contentsOf: library).write(to: copy, options: .atomic)
        var job = try PropertyListSerialization.propertyList(from: Data(contentsOf: template), format: nil) as? [String: Any] ?? [:]
        guard job["Label"] != nil else { throw CocoaError(.propertyListReadCorrupt) }
        job["EnvironmentVariables"] = ["DYLD_INSERT_LIBRARIES": copy.path]
        let written = directory.appendingPathComponent("dock-job.plist")
        try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0).write(to: written, options: .atomic)
        return written
    }
}
