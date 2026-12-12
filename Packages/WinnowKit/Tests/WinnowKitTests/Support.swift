import CleanupExecution
import Darwin
import Domain
import FileAccess
import Foundation

/// A disposable directory tree. Destructive tests run only inside one of these.
final class Fixture {
    let root: String

    init() throws {
        let base = NSTemporaryDirectory() + "WinnowTests-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
        root = FileStat.canonicalPath(base)!
    }

    deinit { try? FileManager.default.removeItem(atPath: root) }

    func path(_ relative: String) -> String { root + "/" + relative }

    @discardableResult
    func write(_ relative: String, _ contents: String) throws -> String {
        try write(relative, Data(contents.utf8))
    }

    @discardableResult
    func write(_ relative: String, _ data: Data) throws -> String {
        let full = path(relative)
        try FileManager.default.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try data.write(to: URL(fileURLWithPath: full))
        return full
    }

    func mkdir(_ relative: String) throws {
        try FileManager.default.createDirectory(atPath: path(relative), withIntermediateDirectories: true)
    }

    func setModified(_ relative: String, daysAgo: Double) {
        let date = Date().addingTimeInterval(-daysAgo * 86_400)
        try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path(relative))
    }

    func snapshot(_ relative: String) -> FileSnapshot {
        guard case let .success(snap) = FileStat.snapshot(atPath: path(relative)) else { fatalError("missing \(relative)") }
        return snap
    }

    /// Policy scoped to the fixture so no real user location is ever in play.
    var policy: PathPolicy {
        PathPolicy(home: root, neverScan: [root + "/Library/Mail", root + "/.Trash", root + "/.TestTrash"],
                   neverModify: [root + "/Library/Mail", root + "/.TestTrash", root + "/Library/Developer/Xcode/Archives"],
                   ruleOnlyTrees: [root + "/Library"], exclusions: [])
    }

    /// All file metadata under the fixture, for proving scans are read-only.
    func metadataFingerprint() -> [String: String] {
        var result: [String: String] = [:]
        let enumerator = FileManager.default.enumerator(atPath: root)
        while let relative = enumerator?.nextObject() as? String {
            var st = stat()
            guard lstat(path(relative), &st) == 0 else { continue }
            result[relative] = "\(st.st_ino)-\(st.st_size)-\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)-\(st.st_mode)"
        }
        return result
    }
}

/// Moves "trashed" items into a folder inside the fixture instead of the user's Trash.
struct FixtureTrash: MutationFileSystem {
    let folder: String
    var failWith: MutationError?

    init(fixture: Fixture, failWith: MutationError? = nil) throws {
        folder = fixture.path(".TestTrash")
        self.failWith = failWith
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }

    func moveToTrash(_ path: String) throws -> String {
        if let failWith { throw failWith }
        let destination = folder + "/" + UUID().uuidString.prefix(8) + "-" + PathPolicy.lastComponent(path)
        guard rename(path, destination) == 0 else { throw MutationError.posix(errno) }
        return destination
    }

    func moveWithoutReplacing(_ source: String, to destination: String) throws {
        try TrashFileSystem().moveWithoutReplacing(source, to: destination)
    }
}

struct FakeOwners: OwnerActivityChecking {
    let running: [String: String]

    func runningOwners(_ bundleIDs: [String]) async -> [String] {
        bundleIDs.compactMap { running[$0] }
    }
}

struct FakeApps: InstalledAppLookup {
    let names: [String: String]

    func appName(forBundleID bundleID: String) -> String? { names[bundleID] }
}

func record(_ fixture: Fixture, _ relative: String, root: String? = nil) -> FileRecord {
    FileRecord(path: fixture.path(relative), snapshot: fixture.snapshot(relative), rootPath: root ?? fixture.root,
               volumeName: "Test", isCloudBacked: false)
}

/// Runs Vision-backed work on a dispatch queue and awaits it. Vision's synchronous requests block their thread while
/// they finish on Swift's shared thread pool, so calling them straight from a test thread can use up that pool on a
/// small CI machine and hang the run. Awaiting frees the test's thread instead.
func offPool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) }
    }
}

func randomData(_ count: Int, seed: UInt8 = 1) -> Data {
    var state = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 | 1
    return Data((0..<count).map { _ in
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return UInt8(truncatingIfNeeded: state)
    })
}
