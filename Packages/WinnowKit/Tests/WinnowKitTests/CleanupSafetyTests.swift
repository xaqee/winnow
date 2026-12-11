import CleanupExecution
import CleanupPlanning
import Darwin
import Domain
import FileAccess
import Foundation
import Testing

/// Release-blocking safety properties of planning and execution.
@Suite("Cleanup safety")
struct CleanupSafetyTests {
    func target(_ fx: Fixture, _ relative: String, ruleRoot: String? = nil) -> PlanTarget {
        PlanTarget(path: fx.path(relative), snapshot: fx.snapshot(relative), scopeRoot: ruleRoot ?? fx.root, ruleRoot: ruleRoot)
    }

    func duplicateItem(_ fx: Fixture, extra: String, keeper: String) -> PlanItem {
        PlanItem(id: "dup:" + extra, section: .duplicates, title: extra, subtitle: "", targets: [target(fx, extra)],
                 reason: .exactDuplicate(groupID: "g", keeper: target(fx, keeper)))
    }

    func fileItem(_ fx: Fixture, _ relative: String) -> PlanItem {
        PlanItem(id: "file:" + relative, section: .largeFiles, title: relative, subtitle: "", targets: [target(fx, relative)], reason: .reviewedFile)
    }

    func executor(_ fx: Fixture, journal: ActionJournal = MemoryJournal(), fs: MutationFileSystem? = nil,
                  owners: OwnerActivityChecking = NoOwnersRunning(), ruleRoots: RuleRoots = []) throws -> CleanupExecutor {
        CleanupExecutor(fileSystem: try fs ?? FixtureTrash(fixture: fx), journal: journal, policy: fx.policy, owners: owners,
                        ruleRoots: ruleRoots, allowlist: [fx.root])
    }

    @Test func verifiedDuplicateMovesAndIsJournaled() async throws {
        let fx = try Fixture()
        let data = randomData(40_000)
        try fx.write("keep.bin", data)
        try fx.write("extra.bin", data)
        let journal = MemoryJournal()
        let plan = PlanBuilder(ruleCatalogVersion: 1).build([duplicateItem(fx, extra: "extra.bin", keeper: "keep.bin")])
        let report = try await executor(fx, journal: journal).execute(plan)
        #expect(report.movedObjects == 1)
        #expect(!FileStat.exists(fx.path("extra.bin")))
        #expect(FileStat.exists(fx.path("keep.bin")))
        let records = try journal.actions()
        #expect(records.count == 1)
        #expect(records[0].state == .moved)
        #expect(records[0].trashPath.map(FileStat.exists) == true)
    }

    @Test func changedFileIsLeftInPlace() async throws {
        let fx = try Fixture()
        try fx.write("big.bin", randomData(10_000))
        let item = fileItem(fx, "big.bin")
        try fx.write("big.bin", randomData(12_000, seed: 7))
        let report = try await executor(fx).execute(PlanBuilder(ruleCatalogVersion: 1).build([item]))
        #expect(report.movedObjects == 0)
        #expect(FileStat.exists(fx.path("big.bin")))
        #expect(report.outcomes[0].state == .skipped)
    }

    @Test func changedKeeperKeepsTheCopy() async throws {
        let fx = try Fixture()
        let data = randomData(20_000)
        try fx.write("keep.bin", data)
        try fx.write("extra.bin", data)
        let item = duplicateItem(fx, extra: "extra.bin", keeper: "keep.bin")
        try fx.write("keep.bin", randomData(20_000, seed: 3))
        let report = try await executor(fx).execute(PlanBuilder(ruleCatalogVersion: 1).build([item]))
        #expect(report.movedObjects == 0)
        #expect(FileStat.exists(fx.path("extra.bin")))
    }

    @Test func keeperSelectedElsewhereDropsTheDuplicateAction() throws {
        let fx = try Fixture()
        let data = randomData(20_000)
        try fx.write("keep.bin", data)
        try fx.write("extra.bin", data)
        let plan = PlanBuilder(ruleCatalogVersion: 1).build([duplicateItem(fx, extra: "extra.bin", keeper: "keep.bin"), fileItem(fx, "keep.bin")])
        #expect(plan.items.map(\.id) == ["file:keep.bin"])
        #expect(plan.conflicts.count == 1)
    }

    @Test func nestedSelectionsAndHardLinksFlatten() throws {
        let fx = try Fixture()
        try fx.write("Folder/inner.bin", randomData(1000))
        try fx.write("a.bin", randomData(1000, seed: 2))
        #expect(link(fx.path("a.bin"), fx.path("a-link.bin")) == 0)
        let folder = PlanItem(id: "folder", section: .largeFiles, title: "Folder", subtitle: "", targets: [target(fx, "Folder")], reason: .reviewedFile)
        let plan = PlanBuilder(ruleCatalogVersion: 1).build([folder, fileItem(fx, "Folder/inner.bin"), fileItem(fx, "a.bin"), fileItem(fx, "a-link.bin")])
        #expect(plan.targetCount == 2)
        #expect(plan.items.contains { $0.id == "folder" })
        #expect(!plan.items.contains { $0.id == "file:Folder/inner.bin" })
    }

    @Test func outsideScopeAndSymlinkedAncestorsAreRejected() async throws {
        let fx = try Fixture()
        let outside = try Fixture()
        try outside.write("victim.bin", randomData(1000))
        #expect(symlink(outside.root, fx.path("link")) == 0)
        let viaLink = PlanTarget(path: fx.path("link/victim.bin"), snapshot: outside.snapshot("victim.bin"), scopeRoot: fx.root)
        let direct = PlanTarget(path: outside.path("victim.bin"), snapshot: outside.snapshot("victim.bin"), scopeRoot: outside.root)
        let plan = PlanBuilder(ruleCatalogVersion: 1).build([
            PlanItem(id: "a", section: .largeFiles, title: "a", subtitle: "", targets: [viaLink], reason: .reviewedFile),
            PlanItem(id: "b", section: .largeFiles, title: "b", subtitle: "", targets: [direct], reason: .reviewedFile),
        ])
        let report = try await executor(fx).execute(plan)
        #expect(report.movedObjects == 0)
        #expect(FileStat.exists(outside.path("victim.bin")))
    }

    @Test func ruleTargetsNeedACatalogRoot() async throws {
        let fx = try Fixture()
        try fx.write("Library/Caches/App/blob", randomData(1000))
        try fx.write("Library/Prefs/settings.plist", "x")
        let cacheRoot = fx.path("Library/Caches/App")
        func item(_ relative: String, ruleRoot: String) -> PlanItem {
            PlanItem(id: relative, section: .caches, title: relative, subtitle: "", targets: [target(fx, relative, ruleRoot: ruleRoot)],
                     reason: .cacheRule(ruleID: "app", ruleVersion: 1, ownerBundleIDs: [], ownerName: nil, requiresOwnerClosed: false))
        }
        let plan = PlanBuilder(ruleCatalogVersion: 1).build([
            item("Library/Caches/App/blob", ruleRoot: cacheRoot),
            item("Library/Prefs/settings.plist", ruleRoot: fx.path("Library/Prefs")),
        ])
        let report = try await executor(fx, ruleRoots: [cacheRoot]).execute(plan)
        #expect(!FileStat.exists(fx.path("Library/Caches/App/blob")))
        #expect(FileStat.exists(fx.path("Library/Prefs/settings.plist")))
        #expect(report.movedObjects == 1)
    }

    @Test func libraryFilesNeedARule() async throws {
        let fx = try Fixture()
        try fx.write("Library/Stuff/file.bin", randomData(1000))
        let report = try await executor(fx).execute(PlanBuilder(ruleCatalogVersion: 1).build([fileItem(fx, "Library/Stuff/file.bin")]))
        #expect(report.movedObjects == 0)
        #expect(FileStat.exists(fx.path("Library/Stuff/file.bin")))
    }

    @Test func runningOwnerSkipsTheItem() async throws {
        let fx = try Fixture()
        try fx.write("Library/Caches/Chrome/blob", randomData(1000))
        let root = fx.path("Library/Caches/Chrome")
        let item = PlanItem(id: "chrome", section: .caches, title: "Chrome cache", subtitle: "",
                            targets: [target(fx, "Library/Caches/Chrome/blob", ruleRoot: root)],
                            reason: .cacheRule(ruleID: "c", ruleVersion: 1, ownerBundleIDs: ["com.google.Chrome"], ownerName: "Chrome",
                                               requiresOwnerClosed: true))
        let report = try await executor(fx, owners: FakeOwners(running: ["com.google.Chrome": "Google Chrome"]), ruleRoots: [root])
            .execute(PlanBuilder(ruleCatalogVersion: 1).build([item]))
        #expect(report.movedObjects == 0)
        #expect(report.outcomes[0].messages.first?.contains("Google Chrome is open") == true)
        #expect(FileStat.exists(fx.path("Library/Caches/Chrome/blob")))
    }

    @Test func trashFailureNeverDeletes() async throws {
        let fx = try Fixture()
        try fx.write("big.bin", randomData(1000))
        let journal = MemoryJournal()
        let report = try await executor(fx, journal: journal, fs: FixtureTrash(fixture: fx, failWith: .trashUnavailable))
            .execute(PlanBuilder(ruleCatalogVersion: 1).build([fileItem(fx, "big.bin")]))
        #expect(report.movedObjects == 0)
        #expect(report.outcomes[0].state == .failed)
        #expect(FileStat.exists(fx.path("big.bin")))
        #expect(try journal.actions().first?.state == .failed)
    }

    @Test func restoreNeverOverwrites() async throws {
        let fx = try Fixture()
        try fx.write("photo.jpg", randomData(1000))
        let journal = MemoryJournal()
        let exec = try executor(fx, journal: journal)
        _ = await exec.execute(PlanBuilder(ruleCatalogVersion: 1).build([fileItem(fx, "photo.jpg")]))
        let moved = try #require(try journal.actions().first)

        try fx.write("photo.jpg", "a new file took its place")
        #expect(await exec.restore(moved) == .destinationOccupied)
        #expect(try String(contentsOfFile: fx.path("photo.jpg"), encoding: .utf8) == "a new file took its place")

        try fx.mkdir("Elsewhere")
        #expect(await exec.restore(moved, into: fx.path("Elsewhere")) == .restored(fx.path("Elsewhere/photo.jpg")))
        #expect(try journal.actions().first?.state == .restored)
    }

    @Test func interruptedMovesReconcileWithoutRetry() async throws {
        let fx = try Fixture()
        try fx.write("still-here.bin", randomData(100))
        let journal = MemoryJournal()
        let plan = UUID()
        let snap = fx.snapshot("still-here.bin")
        try journal.insert(ActionRecord(planID: plan, itemID: "a", itemTitle: "a", section: .largeFiles, originalPath: fx.path("still-here.bin"),
                                        identity: snap.identity, logicalSize: 100, modified: snap.modified, reasonKind: "k", reasonDetail: "",
                                        state: .prepared))
        try journal.insert(ActionRecord(planID: plan, itemID: "b", itemTitle: "b", section: .largeFiles, originalPath: fx.path("vanished.bin"),
                                        identity: FileIdentity(device: 1, inode: 99), logicalSize: 100, modified: Date(), reasonKind: "k",
                                        reasonDetail: "", state: .prepared))
        let records = try await executor(fx, journal: journal).reconcile()
        #expect(records.first { $0.itemID == "a" }?.state == .failed)
        #expect(records.first { $0.itemID == "b" }?.state == .ambiguous)
    }

    @Test func emptiedTrashIsDetected() async throws {
        let fx = try Fixture()
        try fx.write("gone.bin", randomData(100))
        let journal = MemoryJournal()
        let exec = try executor(fx, journal: journal)
        _ = await exec.execute(PlanBuilder(ruleCatalogVersion: 1).build([fileItem(fx, "gone.bin")]))
        let moved = try #require(try journal.actions().first?.trashPath)
        try FileManager.default.removeItem(atPath: moved) // simulates the user emptying Trash
        let records = await exec.reconcile()
        #expect(records.first?.state == .gone)
    }
}
