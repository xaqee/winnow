import Categorization
import CleanupRules
import Darwin
import Domain
import DuplicateEngine
import FileAccess
import Foundation
import Persistence
import SemanticSimilarity
import Testing
@testable import ScanEngine

@Suite("Path policy")
struct PathPolicyTests {
    @Test func containmentIsComponentAware() {
        #expect(PathPolicy.isWithin("/a/b/c", "/a/b"))
        #expect(PathPolicy.isWithin("/a/b", "/a/b"))
        #expect(!PathPolicy.isWithin("/a/bc", "/a/b"))
        #expect(!PathPolicy.isWithin("/a", "/a/b"))
    }

    @Test func nestedRootsCollapse() {
        let roots = PathPolicy.collapseNested(["/u/Documents/Work", "/u/Documents", "/u/Downloads", "/u/Documents"])
        #expect(roots == ["/u/Documents", "/u/Downloads"])
    }

    @Test func libraryNeedsAMatchingRule() {
        let policy = PathPolicy.standard(home: "/Users/me", appDataPaths: ["/Users/me/Library/Application Support/ClearSpace"])
        let cache = "/Users/me/Library/Caches/Google/Chrome/Default"
        #expect(!policy.mayModify(cache))
        #expect(policy.mayModify(cache, ruleRoot: "/Users/me/Library/Caches/Google/Chrome"))
        #expect(!policy.mayModify("/Users/me/Library/Caches/Google/Chrome", ruleRoot: "/Users/me/Library/Caches/Google/Chrome"))
        #expect(!policy.mayModify("/Users/me/Library/Developer/Xcode/Archives/2024", ruleRoot: "/Users/me/Library/Developer/Xcode/Archives"))
        #expect(!policy.mayModify("/Users/me/Library/Mail/V10", ruleRoot: "/Users/me/Library/Mail"))
        #expect(!policy.mayModify("/Users/me/Library/Application Support/ClearSpace/Journal.sqlite"))
        #expect(policy.mayModify("/Users/me/Downloads/setup.dmg"))
        #expect(!policy.mayModify("/Volumes/Backup/.Trashes"))
    }

    @Test func exclusionsApplyEverywhere() {
        let policy = PathPolicy.standard(home: "/Users/me", appDataPaths: []).withExclusions(["/Users/me/Documents/Keep"])
        #expect(policy.shouldSkipScanning("/Users/me/Documents/Keep/a.pdf"))
        #expect(!policy.mayModify("/Users/me/Documents/Keep/a.pdf"))
        #expect(policy.mayModify("/Users/me/Documents/Other/a.pdf"))
    }
}

@Suite("Metadata scan")
struct ScanTests {
    @Test func scanIsReadOnlyAndAccountsHonestly() throws {
        let fx = try Fixture()
        try fx.write("Docs/report.pdf", randomData(200_000))
        try fx.write("Docs/notes.txt", "hello")
        try fx.write("Media/clip.mov", randomData(700_000, seed: 2))
        try fx.write("Media/small.jpg", randomData(20_000, seed: 6))
        try fx.write("Media/Photo.app/Contents/MacOS/bin", randomData(300_000, seed: 3))
        try fx.write("Code/project/.git/HEAD", "ref")
        try fx.write("Code/project/big.bin", randomData(100_000, seed: 4))
        try fx.write(".hidden/secret.bin", randomData(100_000, seed: 5))
        #expect(link(fx.path("Media/clip.mov"), fx.path("Media/hardlink.mov")) == 0)
        #expect(symlink(fx.path("Docs"), fx.path("Shortcut")) == 0)

        let before = fx.metadataFingerprint()
        let result = MetadataScanner(location: ScanLocation(path: fx.root, displayName: "Fixture"), policy: fx.policy,
                                     cancel: CancellationFlag()) { _, _, _ in }.run()
        #expect(fx.metadataFingerprint() == before, "scanning must not change any file metadata")

        let paths = Set(result.files.map(\.path))
        #expect(paths.contains(fx.path("Docs/report.pdf")))
        #expect(paths.contains(fx.path("Docs/notes.txt")), "small documents are still analyzable")
        #expect(paths.contains(fx.path("Media/small.jpg")), "small pictures are kept for similarity checks")
        #expect(!paths.contains(fx.path("Media/Photo.app/Contents/MacOS/bin")), "packages are opaque")
        #expect(!paths.contains(fx.path("Code/project/big.bin")), "project contents are not analyzed")
        #expect(!paths.contains(fx.path(".hidden/secret.bin")))
        #expect(paths.filter { $0.hasSuffix(".mov") }.count == 1, "hard links are one object")
        #expect(!paths.contains { $0.contains("Shortcut") }, "symlinks are not followed")

        let pkg = result.tree.children.first { $0.name == "Media" }?.children.first { $0.name == "Photo.app" }
        #expect(pkg?.kind == .package)
        #expect((pkg?.logicalSize ?? 0) == 300_000)
        #expect(result.coverage.state == .done)
        #expect(result.tree.logicalSize == 200_000 + 5 + 700_000 + 20_000 + 300_000 + 3 + 100_000 + 100_000)
    }

    @Test func missingRootIsReportedNotZero() {
        let result = MetadataScanner(location: ScanLocation(path: "/nonexistent-\(UUID())", displayName: "Gone"),
                                     policy: PathPolicy.standard(home: "/tmp", appDataPaths: []), cancel: CancellationFlag()) { _, _, _ in }.run()
        #expect(result.coverage.state == .missing)
    }

    @Test func managedLibraryRootIsNeverOpened() throws {
        let fx = try Fixture()
        try fx.write("Pictures/Photos Library.photoslibrary/originals/A/photo.jpg", randomData(200_000))
        let library = fx.path("Pictures/Photos Library.photoslibrary")
        let result = MetadataScanner(location: ScanLocation(path: library, displayName: "Photos Library"), policy: fx.policy,
                                     cancel: CancellationFlag()) { _, _, _ in }.run()
        #expect(result.coverage.state == .notScanned, "a dropped Photos library is refused, not read")
        #expect(result.files.isEmpty)
        #expect(result.tree.children.isEmpty)
    }
}

@Suite("Exact duplicates")
struct DuplicateTests {
    @Test func identicalFilesGroupAndKeeperPrefersDocuments() throws {
        let fx = try Fixture()
        let data = randomData(50_000)
        try fx.write("Downloads/photo (1).jpg", data)
        try fx.write("Documents/photo.jpg", data)
        try fx.write("Desktop/photo copy.jpg", data)
        try fx.write("Documents/other.jpg", randomData(50_000, seed: 9))
        try fx.write("Documents/empty-a", Data())
        try fx.write("Documents/empty-b", Data())
        let files = ["Downloads/photo (1).jpg", "Documents/photo.jpg", "Desktop/photo copy.jpg", "Documents/other.jpg",
                     "Documents/empty-a", "Documents/empty-b"].map { record(fx, $0) }
        let groups = DuplicateFinder(preferredKeeperFolders: [fx.path("Documents")], discouragedKeeperFolders: [fx.path("Downloads")])
            .findGroups(in: files, cancel: CancellationFlag())
        #expect(groups.count == 1)
        #expect(groups[0].copies.count == 3)
        #expect(groups[0].suggestedKeeper == fx.path("Documents/photo.jpg"))
        #expect(groups[0].reclaimableSize == 100_000)
        #expect(groups[0].proposedExtras(keeper: groups[0].suggestedKeeper).count == 2)
    }

    @Test func hardLinksAreNotDuplicates() throws {
        let fx = try Fixture()
        try fx.write("a.bin", randomData(20_000))
        #expect(link(fx.path("a.bin"), fx.path("b.bin")) == 0)
        let groups = DuplicateFinder().findGroups(in: [record(fx, "a.bin"), record(fx, "b.bin")], cancel: CancellationFlag())
        #expect(groups.isEmpty)
    }

    @Test func sameSizeDifferentBytesAreNotDuplicates() throws {
        let fx = try Fixture()
        var data = randomData(100_000)
        try fx.write("a.bin", data)
        data[60_000] ^= 0xff // outside every sampled window
        try fx.write("b.bin", data)
        let groups = DuplicateFinder().findGroups(in: [record(fx, "a.bin"), record(fx, "b.bin")], cancel: CancellationFlag())
        #expect(groups.isEmpty)
    }

    @Test func differingFinderTagsBlockAutoSelection() throws {
        let fx = try Fixture()
        let data = randomData(10_000)
        try fx.write("a.bin", data)
        try fx.write("b.bin", data)
        let tag = Data("bplist00".utf8)
        _ = tag.withUnsafeBytes { setxattr(fx.path("b.bin"), ExtendedAttributes.userTags, $0.baseAddress, tag.count, 0, 0) }
        let groups = DuplicateFinder().findGroups(in: [record(fx, "a.bin"), record(fx, "b.bin")], cancel: CancellationFlag())
        #expect(groups.count == 1)
        #expect(groups[0].warnings.contains(.metadataDiffers))
        #expect(groups[0].proposedExtras(keeper: groups[0].suggestedKeeper).isEmpty)
    }

    @Test func onlyCopyOnAnotherDriveIsNotProposed() throws {
        let fx = try Fixture()
        let data = randomData(10_000)
        let a = try fx.write("a.bin", data), b = try fx.write("b.bin", data)
        let ra = FileRecord(path: a, snapshot: fx.snapshot("a.bin"), rootPath: fx.root, volumeName: "Macintosh HD", isCloudBacked: false)
        let rb = FileRecord(path: b, snapshot: fx.snapshot("b.bin"), rootPath: fx.root, volumeName: "Backup", isCloudBacked: false)
        let group = DuplicateGroup(id: "g", contentHash: "h", eachSize: 10_000, copies: [ra, rb], suggestedKeeper: a,
                                   warnings: [.spansVolumes], verifiedAt: Date())
        #expect(group.proposedExtras(keeper: a).isEmpty)
    }
}

@Suite("Similarity and categories")
struct AnalysisTests {
    @Test func minHashTracksOverlap() {
        let words = (0..<400).map { "word\($0 % 97)x\($0)" }
        var edited = words
        for i in stride(from: 0, to: 400, by: 40) { edited[i] = "changed\(i)" }
        let hasher = MinHasher()
        let a = hasher.signature(of: MinHasher.shingles(words))
        let b = hasher.signature(of: MinHasher.shingles(edited))
        let c = hasher.signature(of: MinHasher.shingles((0..<400).map { "other\($0)" }))
        #expect(MinHasher.similarity(a, a) == 1)
        #expect(MinHasher.similarity(a, b) > 0.5)
        #expect(MinHasher.similarity(a, c) < 0.1)
    }

    @Test func documentsWithChangedTotalsAreNotCopies() throws {
        let fx = try Fixture()
        let body = (0..<120).map { "Line \($0) of the service agreement describes delivery terms and support coverage." }.joined(separator: " ")
        try fx.write("invoice-a.txt", body + " Total due 1,240.00 EUR")
        try fx.write("invoice-b.txt", body + " Total due 1,420.00 EUR")
        try fx.write("copy-a.md", body)
        try fx.write("copy-b.txt", body + "\n")
        let finder = NearDuplicateFinder(exactGroups: [])
        let control = WorkControl(cancel: CancellationFlag(), gate: PauseGate()) {}
        let pairs = finder.documentPairs(["invoice-a.txt", "invoice-b.txt", "copy-a.md", "copy-b.txt"].map { record(fx, $0) }, control: control)
        let invoice = pairs.first { Set([$0.a.name, $0.b.name]) == ["invoice-a.txt", "invoice-b.txt"] }
        let copy = pairs.first { Set([$0.a.name, $0.b.name]) == ["copy-a.md", "copy-b.txt"] }
        #expect(invoice?.relationship == .editedVersion)
        #expect(invoice?.differences.contains { $0.label == "Numbers and dates" && $0.differs } == true)
        #expect(copy?.relationship == .likelyCopy)
    }

    @Test func categoriesCarryEvidence() throws {
        let fx = try Fixture()
        try fx.write("Downloads/Installer.dmg", randomData(1000))
        try fx.write("Desktop/Screenshot 2026-01-02 at 10.00.00.png", randomData(1000))
        try fx.write("Documents/march.txt", "INVOICE\nInvoice number 4471\nBill to: Example Ltd\nSubtotal $120.00\nVAT 20%\nTotal due $144.00")
        try fx.write("Documents/code.txt", "The syntax tree is a data structure used by compilers and has no prices.")
        let categorizer = Categorizer(mode: .contentAware)
        let installer = categorizer.classify(record(fx, "Downloads/Installer.dmg"))
        #expect(installer.contains { $0.category == .installers && $0.band == .certain })
        let shot = categorizer.classify(record(fx, "Desktop/Screenshot 2026-01-02 at 10.00.00.png"))
        #expect(shot.contains { $0.category == .screenshots && $0.evidenceKind == .fileName })
        let invoice = categorizer.classify(record(fx, "Documents/march.txt"))
        #expect(invoice.contains { $0.category == .receipts && $0.band >= .likely && $0.evidence.contains("invoice") })
        #expect(categorizer.classify(record(fx, "Documents/code.txt")).isEmpty, "“syntax” must not match “tax”")
    }
}

@Suite("Cleanup rules")
struct RuleTests {
    func rule(_ id: String, root: String, strategy: MemberStrategy, safety: RuleSafety = .regenerableKnown) -> CleanupRule {
        CleanupRule(id: id, version: 1, category: .appCache, name: id, ownerBundleIDs: [], ownerName: nil, root: root,
                    strategy: strategy, safety: safety, requiresOwnerClosed: false, rebuild: "Rebuilt on demand")
    }

    @Test func membershipIsFrozenAtReview() throws {
        let fx = try Fixture()
        try fx.write("Library/Caches/App/a.cache", randomData(5000))
        try fx.write("Library/Caches/App/sub/b.cache", randomData(5000))
        let evaluator = RuleEvaluator(home: fx.root, rules: [rule("app", root: "~/Library/Caches/App", strategy: .contents(subpaths: [""]))],
                                      policy: fx.policy)
        let findings = evaluator.evaluate(cancel: CancellationFlag())
        #expect(findings.count == 1)
        #expect(Set(findings[0].members.map(\.path)) == [fx.path("Library/Caches/App/a.cache"), fx.path("Library/Caches/App/sub")])
        #expect(findings[0].members.allSatisfy { $0.allowedRoot == fx.path("Library/Caches/App") })
        #expect(findings[0].logicalSize == 10_000)
        // Folder members carry their measured contents, not the directory entry size.
        #expect(findings[0].members.reduce(0) { $0 + $1.logicalSize } == 10_000)
    }

    @Test func oldLogsOnlyAndReportOnlyHasNoMembers() throws {
        let fx = try Fixture()
        try fx.write("Library/Logs/old.log", "old")
        try fx.write("Library/Logs/new.log", "new")
        fx.setModified("Library/Logs/old.log", daysAgo: 45)
        try fx.write("Library/Caches/Shared/blob", randomData(4000))
        let evaluator = RuleEvaluator(home: fx.root, rules: [
            rule("logs", root: "~/Library/Logs", strategy: .filesOlderThan(days: 30), safety: .manualReview),
            rule("shared", root: "~/Library/Caches/Shared", strategy: .reportOnly, safety: .sharedOrAmbiguous),
        ], policy: fx.policy)
        let findings = evaluator.evaluate(cancel: CancellationFlag())
        #expect(findings.first { $0.rule.id == "logs" }?.members.map(\.path) == [fx.path("Library/Logs/old.log")])
        let shared = findings.first { $0.rule.id == "shared" }
        #expect(shared?.members.isEmpty == true)
        #expect(shared?.isSelectable == false)
        #expect((shared?.logicalSize ?? 0) == 4000)
    }

    @Test func catalogIsWellFormed() {
        let ids = RuleCatalog.rules.map(\.id)
        #expect(Set(ids).count == ids.count)
        for rule in RuleCatalog.rules {
            // Only report-only rules may measure outside home, such as /Library/Caches.
            #expect(rule.root.hasPrefix("~/") || (!rule.isSelectable && rule.root.hasPrefix("/")))
            #expect(!rule.rebuild.isEmpty)
            if !rule.isSelectable { #expect(rule.lockLabel != nil) }
            // Per-app rules take their owner from each folder's bundle identifier.
            if rule.requiresOwnerClosed, rule.strategy != .perAppFolders { #expect(!rule.ownerBundleIDs.isEmpty) }
            if case let .namedSubfolders(names) = rule.strategy {
                #expect(!names.isEmpty && names.allSatisfy { !$0.isEmpty && !$0.contains("/") && $0 != "." && $0 != ".." })
            }
        }
        #expect(RuleCatalog.rules.first { $0.id == "xcode.archives" }?.isSelectable == false)
    }
}

@Suite("Persistence")
struct PersistenceTests {
    @Test func journalRoundTrip() throws {
        let store = try JournalStore()
        let plan = UUID()
        try store.recordPlan(PlanRecord(id: plan, createdAt: Date(), ruleCatalogVersion: 1, policyVersion: 1, itemCount: 1, logicalSize: 10))
        let record = ActionRecord(planID: plan, itemID: "i", itemTitle: "File", section: .duplicates, originalPath: "/a/b",
                                  identity: FileIdentity(device: 1, inode: .max), logicalSize: 10, modified: Date(timeIntervalSince1970: 5),
                                  reasonKind: "k", reasonDetail: "d", state: .prepared)
        try store.insert(record)
        try store.update(record.id, state: .moved, trashPath: "/t/b", message: nil)
        let loaded = try store.actions()
        #expect(loaded.count == 1)
        #expect(loaded[0].state == .moved)
        #expect(loaded[0].trashPath == "/t/b")
        #expect(loaded[0].identity.inode == .max)
    }

    @Test func overridesPersist() throws {
        let store = try CategoryOverrideStore()
        try store.set(.rejected, path: "/a.pdf", category: .receipts, taxonomyVersion: "1")
        #expect(try store.all()["receipts|/a.pdf"] == .rejected)
        try store.set(nil, path: "/a.pdf", category: .receipts, taxonomyVersion: "1")
        #expect(try store.all().isEmpty)
    }
}
