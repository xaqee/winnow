import CleanupExecution
import CleanupPlanning
import CleanupRules
import Domain
import FileAccess
import Foundation
import Testing

/// Per-app caches in ~/Library/Caches. Only a folder named exactly by an installed app's
/// bundle identifier is selectable, and the executor re-derives that on its own.
@Suite("System caches")
struct SystemCacheTests {
    static let apps = FakeApps(names: ["org.videolan.vlc": "VLC", "com.example.Editor": "Editor", "com.example.ClearSpace": "ClearSpace"])
    static let ownCache = "Library/Caches/com.example.ClearSpace"

    /// One app-owned folder per kind of evidence, plus Apple and unidentified folders, a shared
    /// store another rule claims, and this app's own cache.
    func makeCaches(_ fx: Fixture) throws {
        try fx.write("Library/Caches/org.videolan.vlc/art/cover.jpg", randomData(6000))
        try fx.write("Library/Caches/org.videolan.vlc/Cache.db", randomData(4000))
        try fx.write("Library/Caches/com.example.Editor/blob", randomData(2000))
        try fx.write("Library/Caches/com.apple.helpd/index", randomData(3000))
        try fx.write("Library/Caches/GeoServices/tiles", randomData(1000))
        try fx.write("Library/Caches/com.example.uninstalled/blob", randomData(1000))
        try fx.write("Library/Caches/org.swift.swiftpm/repositories/pack", randomData(5000))
        try fx.write(Self.ownCache + "/thumbs", randomData(1000))
    }

    /// The fixture policy with this app's own cache protected, as AppServices sets it up.
    func policy(_ fx: Fixture) -> PathPolicy {
        let base = fx.policy
        return PathPolicy(home: base.home, neverScan: base.neverScan + [fx.path(Self.ownCache)],
                          neverModify: base.neverModify + [fx.path(Self.ownCache)], ruleOnlyTrees: base.ruleOnlyTrees, exclusions: [])
    }

    /// The real catalog, minus rules that would read real locations outside the fixture.
    func evaluate(_ fx: Fixture) -> [CacheFinding] {
        RuleEvaluator(home: fx.root, rules: RuleCatalog.rules.filter { $0.root.hasPrefix("~/") }, policy: policy(fx), apps: Self.apps)
            .evaluate(cancel: CancellationFlag())
            .filter { $0.rule.category == .systemCache }
    }

    func executor(_ fx: Fixture, owners: OwnerActivityChecking = NoOwnersRunning(), journal: ActionJournal = MemoryJournal()) throws -> CleanupExecutor {
        CleanupExecutor(fileSystem: try FixtureTrash(fixture: fx), journal: journal, policy: policy(fx), owners: owners,
                        ruleRoots: RuleCatalog.ruleRoots(home: fx.root), allowlist: [fx.root])
    }

    /// The plan item the app builds from a finding (mirrors AppModel.cacheItem).
    func item(_ finding: CacheFinding) -> PlanItem {
        PlanItem(
            id: "cache:" + finding.id, section: .caches, title: finding.title, subtitle: "",
            targets: finding.members.map {
                PlanTarget(path: $0.path, snapshot: $0.snapshot, scopeRoot: $0.allowedRoot, ruleRoot: $0.allowedRoot, contentSize: $0.logicalSize)
            },
            reason: .cacheRule(ruleID: finding.rule.id, ruleVersion: finding.rule.version, ownerBundleIDs: finding.rule.ownerBundleIDs,
                               ownerName: finding.rule.ownerName, requiresOwnerClosed: finding.rule.requiresOwnerClosed)
        )
    }

    /// A hand-made rule item, as a tampered or buggy plan might name it.
    func forged(_ fx: Fixture, _ relative: String, ruleRoot: String, owners: [String], requiresOwnerClosed: Bool = true) -> PlanItem {
        let root = fx.path(ruleRoot)
        return PlanItem(
            id: relative, section: .caches, title: relative, subtitle: "",
            targets: [PlanTarget(path: fx.path(relative), snapshot: fx.snapshot(relative), scopeRoot: root, ruleRoot: root)],
            reason: .cacheRule(ruleID: "user.caches.perapp", ruleVersion: 1, ownerBundleIDs: owners, ownerName: nil,
                               requiresOwnerClosed: requiresOwnerClosed)
        )
    }

    @Test func onlyFoldersNamedByAnInstalledAppAreSelectable() throws {
        let fx = try Fixture()
        try makeCaches(fx)
        let before = fx.metadataFingerprint()
        let findings = evaluate(fx)
        #expect(fx.metadataFingerprint() == before, "Evaluating caches must not change anything")

        let selectable = findings.filter(\.isSelectable)
        #expect(selectable.map(\.title) == ["VLC cache", "Editor cache"])
        let vlc = try #require(selectable.first)
        #expect(vlc.ruleRoot == fx.path("Library/Caches/org.videolan.vlc"))
        #expect(Set(vlc.members.map(\.path)) == [fx.path("Library/Caches/org.videolan.vlc/art"), fx.path("Library/Caches/org.videolan.vlc/Cache.db")])
        #expect(vlc.members.allSatisfy { $0.allowedRoot == vlc.ruleRoot })
        #expect(vlc.rule.ownerBundleIDs == ["org.videolan.vlc"])
        #expect(vlc.rule.requiresOwnerClosed)
        #expect(vlc.rule.safety == .manualReview)
        #expect(vlc.logicalSize == 10_000)

        let apple = try #require(findings.first { $0.rule.id == "user.caches.apple" })
        #expect(!apple.isSelectable)
        #expect(apple.members.isEmpty)
        #expect(apple.logicalSize == 3000)
        let unidentified = try #require(findings.first { $0.rule.id == "user.caches.unidentified" })
        #expect(!unidentified.isSelectable)
        #expect(unidentified.logicalSize == 2000, "GeoServices and a bundle identifier with no installed app")

        // The shared store is left to its own report-only rule, and this app's cache is never offered.
        let paths = findings.flatMap { [$0.location] + $0.members.map(\.path) }
        #expect(!paths.contains { $0.contains("org.swift.swiftpm") || $0.contains("com.example.ClearSpace") })
    }

    @Test func lockedFindingsListEachFolder() throws {
        let fx = try Fixture()
        try makeCaches(fx)
        try fx.write("Library/Caches/GeoServices/more", randomData(3000))
        try fx.write("Library/Caches/com.example.private/secret/key", randomData(500))
        let secret = fx.path("Library/Caches/com.example.private/secret")
        chmod(secret, 0)
        defer { chmod(secret, 0o755) }
        let findings = evaluate(fx)

        let apple = try #require(findings.first { $0.rule.id == "user.caches.apple" })
        #expect(apple.breakdown.map(\.name) == ["com.apple.helpd"])
        let unidentified = try #require(findings.first { $0.rule.id == "user.caches.unidentified" })
        #expect(unidentified.breakdown.map(\.name) == ["GeoServices", "com.example.uninstalled", "com.example.private"], "Largest first")
        #expect(unidentified.breakdown.map(\.isPartlyUnreadable) == [false, false, true])
        #expect(unidentified.breakdown.reduce(0) { $0 + $1.allocatedSize } == unidentified.allocatedSize)
        #expect(findings.filter(\.isSelectable).allSatisfy { $0.breakdown.isEmpty }, "Breakdowns are for locked rows only")

        // Report-only rules list what is inside them too.
        let shared = RuleEvaluator(home: fx.root, rules: RuleCatalog.rules.filter { $0.id == "tool.swiftpm.cache" }, policy: policy(fx))
            .evaluate(cancel: CancellationFlag())
        #expect(shared.first?.breakdown.map(\.name) == ["repositories"])
    }

    @Test func ruleRootsAcceptOnlyAppNamedFoldersDirectlyInCaches() {
        let home = "/Users/me"
        let caches = home + "/Library/Caches"
        let roots = RuleCatalog.ruleRoots(home: home)
        #expect(roots.perAppBundleID(of: caches + "/org.videolan.vlc") == "org.videolan.vlc")
        #expect(roots.contains(caches + "/Google/Chrome"), "Fixed catalog roots still qualify")
        #expect(roots.contains(caches + "/com.spotify.client"))
        #expect(roots.perAppBundleID(of: caches + "/com.spotify.client") == nil, "Folders with their own rule are not per-app")
        #expect(!RuleCatalog.allowedRoots(home: home).contains(caches), "The whole Caches folder is never a rule root")
        for rejected in [
            caches, caches + "/", home + "/Library", "/Library/Caches/org.videolan.vlc",
            caches + "/com.apple.helpd", caches + "/COM.APPLE.helpd",
            caches + "/org.swift.swiftpm", caches + "/ORG.SWIFT.SWIFTPM", caches + "/Homebrew", caches + "/Google",
            caches + "/org.videolan.vlc/sub", caches + "//org.videolan.vlc", caches + "/org.videolan.vlc/",
            caches + "/..", caches + "/.hidden.app", caches + "/org..vlc", caches + "/org.video lan.vlc",
            home + "/Library/Preferences/org.videolan.vlc",
        ] {
            #expect(!roots.contains(rejected), "\(rejected)")
        }
    }

    @Test func bundleIdentifierShape() {
        for name in ["org.videolan.vlc", "com.todesktop.230313mzl4w4u92", "us.zoom.xos", "com.hnc.Discord", "a.b"] {
            #expect(BundleIdentifier.isThirdParty(name), "\(name)")
        }
        for name in ["", ".", "..", "Homebrew", "GeoServices", "com.apple.Music", "COM.Apple.Music", ".hidden.app", "org..vlc", "org.vlc.",
                     "org.video lan", "org.vlc/x", "org.vlç.app", "org.vlc_x.app"] {
            #expect(!BundleIdentifier.isThirdParty(name), "\(name)")
        }
    }

    @Test func appCacheContentsMoveAndTheFolderStays() async throws {
        let fx = try Fixture()
        try makeCaches(fx)
        let vlc = try #require(evaluate(fx).first { $0.title == "VLC cache" })
        let journal = MemoryJournal()
        let report = try await executor(fx, journal: journal).execute(PlanBuilder(ruleCatalogVersion: RuleCatalog.version).build([item(vlc)]))
        #expect(report.movedObjects == 2)
        #expect(!FileStat.exists(fx.path("Library/Caches/org.videolan.vlc/Cache.db")))
        #expect(!FileStat.exists(fx.path("Library/Caches/org.videolan.vlc/art")))
        #expect(FileStat.exists(fx.path("Library/Caches/org.videolan.vlc")), "The app's cache folder itself stays")
        #expect(FileStat.exists(fx.path("Library/Caches/com.example.Editor/blob")))
        let records = try journal.actions()
        #expect(records.count == 2)
        #expect(records.allSatisfy { $0.state == .moved && $0.reasonDetail == "rule=user.caches.perapp v1" })
    }

    @Test func runningAppKeepsItsCache() async throws {
        let fx = try Fixture()
        try makeCaches(fx)
        let vlc = try #require(evaluate(fx).first { $0.title == "VLC cache" })
        let report = try await executor(fx, owners: FakeOwners(running: ["org.videolan.vlc": "VLC"]))
            .execute(PlanBuilder(ruleCatalogVersion: RuleCatalog.version).build([item(vlc)]))
        #expect(report.movedObjects == 0)
        #expect(report.outcomes.first?.messages == ["VLC is open, so this was skipped."])
        #expect(FileStat.exists(fx.path("Library/Caches/org.videolan.vlc/Cache.db")))
    }

    @Test func forgedPerAppTargetsAreRejected() async throws {
        let fx = try Fixture()
        try makeCaches(fx)
        try fx.write("Library/Caches/org.videolan.vlc/sub/deep", randomData(500))
        let items = [
            // Apple's caches, a shared store and this app's own data are never per-app roots.
            forged(fx, "Library/Caches/com.apple.helpd/index", ruleRoot: "Library/Caches/com.apple.helpd", owners: ["com.apple.helpd"]),
            forged(fx, "Library/Caches/org.swift.swiftpm/repositories", ruleRoot: "Library/Caches/org.swift.swiftpm", owners: ["org.swift.swiftpm"]),
            forged(fx, Self.ownCache + "/thumbs", ruleRoot: Self.ownCache, owners: ["com.example.ClearSpace"]),
            // Neither the parent itself nor a root nested inside an app folder is a per-app root.
            forged(fx, "Library/Caches/GeoServices", ruleRoot: "Library/Caches", owners: []),
            forged(fx, "Library/Caches/org.videolan.vlc/sub/deep", ruleRoot: "Library/Caches/org.videolan.vlc/sub", owners: ["org.videolan.vlc"]),
            // An app folder named without its own owner check.
            forged(fx, "Library/Caches/com.example.Editor/blob", ruleRoot: "Library/Caches/com.example.Editor", owners: ["com.other.app"]),
            forged(fx, "Library/Caches/org.videolan.vlc/Cache.db", ruleRoot: "Library/Caches/org.videolan.vlc", owners: ["org.videolan.vlc"],
                   requiresOwnerClosed: false),
        ]
        let plan = PlanBuilder(ruleCatalogVersion: RuleCatalog.version).build(items)
        #expect(plan.items.count == items.count)
        let report = try await executor(fx).execute(plan)
        #expect(report.movedObjects == 0)
        #expect(report.outcomes.allSatisfy { $0.state == .skipped && $0.messages == ["This location is protected."] })
        for target in items.flatMap(\.targets) {
            #expect(FileStat.exists(target.path), "\(target.path)")
        }
    }

    // MARK: Music artwork (reviewed Apple app rule)

    static let music = "Library/Caches/com.apple.Music"

    /// Two artwork URL caches (database, log, files) next to Music's own network cache.
    func makeMusicCache(_ fx: Fixture) throws {
        for folder in ["MusicUIArtworkCache", "MusicUIVideoArtworkCache"] {
            try fx.write("\(Self.music)/\(folder)/Cache.db", randomData(3000))
            try fx.write("\(Self.music)/\(folder)/Cache.db-wal", randomData(1000))
            try fx.write("\(Self.music)/\(folder)/fsCachedData/0A1B", randomData(2000))
        }
        try fx.write(Self.music + "/Cache.db", randomData(1500))
        try fx.write(Self.music + "/fsCachedData/77", randomData(500))
    }

    @Test func musicArtworkFoldersMoveWholeAndTheNetworkCacheStays() async throws {
        let fx = try Fixture()
        try makeMusicCache(fx)
        let findings = evaluate(fx)
        let music = try #require(findings.first { $0.rule.id == "apple.music.artwork" })
        #expect(music.isSelectable)
        #expect(music.members.map(\.path) == [fx.path(Self.music + "/MusicUIArtworkCache"), fx.path(Self.music + "/MusicUIVideoArtworkCache")])
        #expect(music.rule.ownerBundleIDs == ["com.apple.Music"])
        #expect(music.rule.requiresOwnerClosed)
        #expect(music.logicalSize == 12_000)
        #expect(findings.first { $0.rule.id == "user.caches.apple" } == nil, "Music's folder belongs to its own rule, not counted twice")

        let report = try await executor(fx).execute(PlanBuilder(ruleCatalogVersion: RuleCatalog.version).build([item(music)]))
        #expect(report.movedObjects == 2)
        #expect(!FileStat.exists(fx.path(Self.music + "/MusicUIArtworkCache")))
        #expect(!FileStat.exists(fx.path(Self.music + "/MusicUIVideoArtworkCache")))
        #expect(FileStat.exists(fx.path(Self.music + "/Cache.db")), "Music's network cache stays")
        #expect(FileStat.exists(fx.path(Self.music + "/fsCachedData/77")))
    }

    @Test func musicRuleAcceptsOnlyItsNamedFolders() async throws {
        let fx = try Fixture()
        try makeMusicCache(fx)
        try fx.write(Self.music + "/MusicUIArtworkCache-old/blob", randomData(500))
        let items = [
            // Music's in-use network cache.
            forged(fx, Self.music + "/Cache.db", ruleRoot: Self.music, owners: ["com.apple.Music"]),
            // A file inside a named folder: moving it alone would split a database from its log.
            forged(fx, Self.music + "/MusicUIArtworkCache/Cache.db", ruleRoot: Self.music, owners: ["com.apple.Music"]),
            forged(fx, Self.music + "/MusicUIArtworkCache-old", ruleRoot: Self.music, owners: ["com.apple.Music"]),
            // A named folder under a root that is not the rule's.
            forged(fx, Self.music + "/MusicUIArtworkCache/fsCachedData", ruleRoot: Self.music + "/MusicUIArtworkCache", owners: ["com.apple.Music"]),
        ]
        let report = try await executor(fx).execute(PlanBuilder(ruleCatalogVersion: RuleCatalog.version).build(items))
        #expect(report.movedObjects == 0)
        #expect(report.outcomes.count == items.count)
        #expect(report.outcomes.allSatisfy { $0.messages == ["This location is protected."] })
        for target in items.flatMap(\.targets) {
            #expect(FileStat.exists(target.path), "\(target.path)")
        }
    }

    @Test func runningMusicKeepsItsArtwork() async throws {
        let fx = try Fixture()
        try makeMusicCache(fx)
        let music = try #require(evaluate(fx).first { $0.rule.id == "apple.music.artwork" })
        let report = try await executor(fx, owners: FakeOwners(running: ["com.apple.Music": "Music"]))
            .execute(PlanBuilder(ruleCatalogVersion: RuleCatalog.version).build([item(music)]))
        #expect(report.movedObjects == 0)
        #expect(report.outcomes.first?.messages == ["Music is open, so this was skipped."])
        #expect(FileStat.exists(fx.path(Self.music + "/MusicUIArtworkCache/Cache.db")))
    }

    @Test func symlinkedArtworkFolderIsNeverAMember() throws {
        let fx = try Fixture()
        try fx.write("Documents/precious/notes.txt", randomData(4000))
        try fx.write(Self.music + "/MusicUIArtworkCache/Cache.db", randomData(3000))
        try FileManager.default.createSymbolicLink(atPath: fx.path(Self.music + "/MusicUIVideoArtworkCache"), withDestinationPath: fx.path("Documents/precious"))
        let music = try #require(evaluate(fx).first { $0.rule.id == "apple.music.artwork" })
        #expect(music.members.map(\.path) == [fx.path(Self.music + "/MusicUIArtworkCache")])
    }
}
