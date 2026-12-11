import Domain
import DuplicateEngine
import FileAccess
import Foundation
import Persistence
import Synchronization
import Testing
@testable import ScanEngine

/// Runs a whole scan of fixture folders and returns the final results.
func runScan(_ request: ScanRequest, refresh: RefreshBase? = nil) async -> (core: CoreScanResult?, content: ContentAnalysisResult?) {
    let session = ScanSession(request: request, refresh: refresh)
    session.start()
    var core: CoreScanResult?
    var content: ContentAnalysisResult?
    for await event in session.events {
        switch event {
        case let .core(result): core = result
        case let .content(result): content = result
        default: break
        }
    }
    return (core, content)
}

func scanRequest(_ fx: Fixture, _ folders: [String], content: Bool = false) -> ScanRequest {
    ScanRequest(locations: folders.map { ScanLocation(path: fx.path($0), displayName: $0) }, includeAppCaches: false,
                contentAnalysis: content, policy: fx.policy, downloadsPath: fx.path("Downloads"))
}

@Suite("Large file criteria")
struct LargeFileCriteriaTests {
    @Test func standardMatchesSizeOrAge() throws {
        let fx = try Fixture()
        try fx.write("big.mov", randomData(1_200_000))
        try fx.write("old.zip", randomData(300_000, seed: 2))
        try fx.write("new.zip", randomData(300_000, seed: 3))
        fx.setModified("old.zip", daysAgo: 400)
        let criteria = LargeFileCriteria(minimumSize: 1_000_000, includeOld: true, oldMinimumSize: 1_000_000, oldAfterDays: 365)
        // Minimums never go below 1 MB, so small fixtures need explicit sizes.
        #expect(criteria.matches(record(fx, "big.mov")))
        #expect(!criteria.matches(record(fx, "old.zip")))

        let loose = LargeFileCriteria(minimumSize: 5_000_000, includeOld: true, oldMinimumSize: 1_000_000, oldAfterDays: 365)
        #expect(!loose.matches(record(fx, "big.mov")))
        #expect(LargeFileCriteria.standard.summary.contains("unchanged for a year"))
    }

    @Test func kindsLimitTheList() throws {
        let fx = try Fixture()
        try fx.write("clip.mov", randomData(1_100_000))
        try fx.write("disk.dmg", randomData(1_100_000, seed: 2))
        let videos = LargeFileCriteria(minimumSize: 1_000_000, includeOld: false, oldMinimumSize: 1_000_000, oldAfterDays: 365, kinds: [.videos])
        #expect(videos.matches(record(fx, "clip.mov")))
        #expect(!videos.matches(record(fx, "disk.dmg")))
        #expect(LargeFileCriteria.Kind.of(extension: "dmg") == .diskImages)
    }

    @Test func cloudFilesAreNeverListed() throws {
        let fx = try Fixture()
        try fx.write("big.mov", randomData(1_200_000))
        let cloud = FileRecord(path: fx.path("big.mov"), snapshot: fx.snapshot("big.mov"), rootPath: fx.root, volumeName: "Test",
                               isCloudBacked: true)
        #expect(!LargeFileCriteria(minimumSize: 1_000_000, includeOld: false, oldMinimumSize: 1_000_000, oldAfterDays: 365).matches(cloud))
    }
}

@Suite("Saved results and refresh")
struct IndexAndRefreshTests {
    @Test func snapshotRoundTripsThroughTheStore() async throws {
        let fx = try Fixture()
        try fx.write("A/one.bin", randomData(120_000))
        try fx.write("A/copy.bin", randomData(120_000))
        try fx.write("B/other.bin", randomData(90_000, seed: 2))
        let request = scanRequest(fx, ["A", "B"])
        let (core, _) = await runScan(request)
        let result = try #require(core)
        #expect(result.duplicates.count == 1)

        let snapshot = ScanSnapshot(settings: ScanSettings(request), core: result,
                                    cursor: ChangeCursor(eventID: 42, volumes: [fx.path("A"): "uuid"]))
        let store = try ScanIndexStore()
        try store.save(try snapshot.archived(), finishedAt: result.finishedAt, formatVersion: ScanSnapshot.formatVersion)
        let stored = try #require(try store.latest())
        let restored = try ScanSnapshot.unarchive(stored.payload)

        #expect(restored.core.files.map(\.path).sorted() == result.files.map(\.path).sorted())
        #expect(restored.core.duplicates.first?.copies.map(\.path).sorted() == result.duplicates.first?.copies.map(\.path).sorted())
        #expect(restored.core.roots.map(\.tree.allocatedSize) == result.roots.map(\.tree.allocatedSize))
        #expect(restored.cursor?.eventID == 42)
        #expect(restored.settings.locations.count == 2)

        try store.clear()
        #expect(try store.latest() == nil)
    }

    @Test func corruptArchivesAreRejected() {
        #expect(throws: (any Error).self) { try ScanSnapshot.unarchive(Data("not a snapshot".utf8)) }
    }

    @Test func revalidationDropsChangedFilesAndReportsTheirLocation() async throws {
        let fx = try Fixture()
        try fx.write("A/one.bin", randomData(120_000))
        try fx.write("A/copy.bin", randomData(120_000))
        try fx.write("B/keep.bin", randomData(90_000, seed: 2))
        let (core, _) = await runScan(scanRequest(fx, ["A", "B"]))
        let snapshot = ScanSnapshot(settings: ScanSettings(scanRequest(fx, ["A", "B"])), core: try #require(core))

        try fx.write("A/copy.bin", randomData(120_000, seed: 9))
        let (checked, changed) = snapshot.revalidated()
        #expect(changed == [fx.path("A")])
        #expect(checked.core.duplicates.isEmpty, "a group that lost a copy to a change cannot stay verified")
        #expect(checked.core.files.contains { $0.path == fx.path("B/keep.bin") })
        #expect(!checked.core.files.contains { $0.path == fx.path("A/copy.bin") })
    }

    @Test func refreshRereadsOnlyChangedLocations() async throws {
        let fx = try Fixture()
        try fx.write("A/one.bin", randomData(120_000))
        try fx.write("B/two.bin", randomData(120_000))
        let request = scanRequest(fx, ["A", "B"])
        let (first, _) = await runScan(request)
        let previous = try #require(first)
        #expect(previous.duplicates.count == 1)

        // A new copy in A only; B is not read again, yet its file joins the refreshed group.
        try fx.write("A/three.bin", randomData(120_000))
        try fx.write("B/unseen.bin", randomData(100_000, seed: 4))
        let base = RefreshBase(previous: previous, previousContent: nil, changedRoots: [fx.path("A")])
        let (second, _) = await runScan(request, refresh: base)
        let refreshed = try #require(second)

        #expect(refreshed.duplicates.count == 1)
        #expect(refreshed.duplicates.first?.copies.count == 3)
        #expect(!refreshed.files.contains { $0.path == fx.path("B/unseen.bin") }, "unchanged locations are reused as they were")
        let bTree = refreshed.roots.first { $0.tree.path == fx.path("B") }?.tree
        #expect(bTree === previous.roots.first { $0.tree.path == fx.path("B") }?.tree)
    }

    @Test func refreshedGroupsDropCopiesThatChanged() throws {
        let fx = try Fixture()
        try fx.write("A/x.bin", randomData(80_000))
        try fx.write("B/y.bin", randomData(80_000))
        try fx.write("B/z.bin", randomData(80_000))
        let finder = DuplicateFinder()
        let files = [record(fx, "A/x.bin", root: fx.path("A")), record(fx, "B/y.bin", root: fx.path("B")),
                     record(fx, "B/z.bin", root: fx.path("B"))]
        let groups = finder.findGroups(in: files, cancel: CancellationFlag())
        #expect(groups.first?.copies.count == 3)

        try fx.write("A/x.bin", randomData(80_000, seed: 7))
        let rescanned = [record(fx, "A/x.bin", root: fx.path("A"))] + files.dropFirst()
        let refreshed = finder.refreshGroups(previous: groups, files: rescanned, changedRoots: [fx.path("A")], cancel: CancellationFlag())
        #expect(refreshed.count == 1)
        #expect(Set(refreshed[0].copies.map(\.path)) == [fx.path("B/y.bin"), fx.path("B/z.bin")])
    }

    @Test func comparisonPointsAtTheFolderThatGrew() throws {
        func folder(_ path: String, _ size: Int64, _ children: [TreeNode] = []) -> TreeNode {
            TreeNode(id: path, name: PathPolicy.lastComponent(path), path: path, kind: .folder, logicalSize: size, allocatedSize: size,
                     fileCount: 1, modified: nil, unreadableCount: 0, children: children)
        }
        let before = folder("/r", 300_000_000, [folder("/r/Projects", 200_000_000, [folder("/r/Projects/app", 150_000_000)]),
                                                folder("/r/Old", 100_000_000)])
        let after = folder("/r", 600_000_000, [folder("/r/Projects", 600_000_000, [folder("/r/Projects/app", 550_000_000)])])
        let summary = ScanComparison.compare(previous: [before], current: [after], previousScan: Date(), minimumDelta: 50_000_000)
        #expect(summary.comparedLocations == 1)
        #expect(summary.changes.first?.path == "/r/Projects/app", "the most specific folder explains the growth")
        #expect(summary.changes.contains { $0.path == "/r/Old" && $0.after == 0 })
        #expect(!summary.changes.contains { $0.path == "/r" })

        let elsewhere = folder("/other", 1)
        #expect(ScanComparison.compare(previous: [before], current: [elsewhere], previousScan: Date()).comparedLocations == 0)
    }

    @Test func changeMonitorReportsNewFiles() async throws {
        let fx = try Fixture()
        try fx.mkdir("Watched")
        let seen = Mutex<[String]>([])
        let monitor = ChangeMonitor(paths: [fx.path("Watched")], since: nil, latency: 0.1) { batch in
            seen.withLock { $0 += batch.paths }
        }
        #expect(monitor.start())
        defer { monitor.stop() }
        try await Task.sleep(for: .milliseconds(300))
        try fx.write("Watched/new.txt", "hello")
        for _ in 0..<50 where seen.withLock({ $0.isEmpty }) {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(seen.withLock { $0.contains { PathPolicy.isWithin($0, fx.path("Watched")) } })
        #expect(ChangeMonitor.volumeUUID(forPath: fx.root) != nil)
    }

    @Test func releasedMonitorIsNotKeptAliveOrCalled() async throws {
        let fx = try Fixture()
        try fx.mkdir("Watched")
        let calls = Mutex(0)
        var monitor: ChangeMonitor? = ChangeMonitor(paths: [fx.path("Watched")], since: nil, latency: 0.05) { _ in
            calls.withLock { $0 += 1 }
        }
        #expect(monitor?.start() == true)
        weak let released = monitor
        monitor = nil
        #expect(released == nil, "the event stream must not keep its monitor alive")
        try fx.write("Watched/new.txt", "hello")
        try await Task.sleep(for: .milliseconds(500))
        #expect(calls.withLock { $0 } == 0)
    }

    @Test func abandonedSessionStopsWorking() async throws {
        let fx = try Fixture()
        try fx.write("A/one.bin", randomData(10_000))
        let session = ScanSession(request: scanRequest(fx, ["A"], content: true))
        let listener = Task { for await _ in session.events {} }
        listener.cancel()
        await listener.value
        #expect(session.isStopped, "a scan nobody listens to any more must stop instead of running to the end")
    }
}
