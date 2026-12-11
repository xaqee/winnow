import CleanupExecution
import CleanupPlanning
import CleanupRules
import Domain
import DuplicateEngine
import FileAccess
import Foundation
import Persistence
import ScanEngine
import Testing

private func makeApp(_ fx: Fixture, _ relative: String, bundleID: String, helper: Bool = false) throws {
    let plist: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleName": "Foo", "CFBundleShortVersionString": "1.2"]
    try fx.write(relative + "/Contents/Info.plist", try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0))
    try fx.write(relative + "/Contents/MacOS/Foo", randomData(50_000))
    if helper { try fx.write(relative + "/Contents/Library/LaunchServices/com.example.foo.helper", "helper") }
}

private func target(_ fx: Fixture, _ relative: String, scope: String) -> PlanTarget {
    PlanTarget(path: fx.path(relative), snapshot: fx.snapshot(relative), scopeRoot: scope)
}

@Suite("App removal")
struct AppRemovalTests {
    let fx: Fixture
    let scope: AppRemovalScope
    let policy: PathPolicy

    init() throws {
        fx = try Fixture()
        scope = AppRemovalScope(home: fx.root, applicationFolders: [fx.path("Applications")], selfBundleID: "com.example.clearspace")
        // Shaped like the standard policy, rooted in the fixture (the real one protects /private/var).
        let lib = fx.root + "/Library"
        let never = [lib + "/Containers", lib + "/Group Containers", lib + "/Mail", fx.path(".TestTrash")]
        policy = PathPolicy(home: fx.root, neverScan: never, neverModify: never + [fx.path("Applications"), lib + "/Preferences"],
                            ruleOnlyTrees: [lib], exclusions: [])
        try makeApp(fx, "Applications/Foo.app", bundleID: "com.example.foo")
        try fx.write("Library/Caches/com.example.foo/Cache.db", randomData(10_000))
        try fx.write("Library/Preferences/com.example.foo.plist", "prefs")
        try fx.write("Library/Application Support/com.example.foo/library.db", "data")
        try fx.write("Library/Caches/com.example.other/keep.db", "other")
    }

    func executor(owners: OwnerActivityChecking = NoOwnersRunning(), withScope: Bool = true) throws -> CleanupExecutor {
        CleanupExecutor(fileSystem: try FixtureTrash(fixture: fx), journal: try JournalStore(), policy: policy, owners: owners,
                        ruleRoots: [], appScope: withScope ? scope : nil)
    }

    func item(_ targets: [PlanTarget], bundleID: String = "com.example.foo", app: String = "Applications/Foo.app") -> PlanItem {
        PlanItem(id: "app:\(bundleID)", section: .apps, title: "Foo", subtitle: "", targets: targets,
                 reason: .appRemoval(bundleID: bundleID, appName: "Foo", appPath: fx.path(app)))
    }

    var appTarget: PlanTarget { target(fx, "Applications/Foo.app", scope: fx.path("Applications")) }
    func related(_ relative: String) -> PlanTarget { target(fx, relative, scope: fx.path("Library")) }

    func plan(_ items: [PlanItem]) -> CleanupPlan { PlanBuilder(ruleCatalogVersion: 1).build(items) }

    @Test func movesTheAppAndItsOwnFiles() async throws {
        let report = try await executor().execute(plan([item([appTarget, related("Library/Caches/com.example.foo"),
                                                              related("Library/Preferences/com.example.foo.plist")])]))
        #expect(report.outcomes.first?.state == .moved)
        #expect(!FileStat.exists(fx.path("Applications/Foo.app")))
        #expect(!FileStat.exists(fx.path("Library/Caches/com.example.foo")))
        #expect(!FileStat.exists(fx.path("Library/Preferences/com.example.foo.plist")))
        #expect(FileStat.exists(fx.path("Library/Application Support/com.example.foo")), "app data needs its own explicit choice")
        #expect(FileStat.exists(fx.path("Library/Caches/com.example.other")))
    }

    @Test func pathsNotDerivedFromTheBundleIDAreProtected() async throws {
        let report = try await executor().execute(plan([item([appTarget, related("Library/Caches/com.example.other")])]))
        #expect(FileStat.exists(fx.path("Library/Caches/com.example.other")))
        #expect(report.outcomes.first?.messages.contains("This location is protected.") == true)
    }

    @Test func anAppWithAPrivilegedHelperStaysAndSoDoItsFiles() async throws {
        try makeApp(fx, "Applications/Helper.app", bundleID: "com.example.helper", helper: true)
        try fx.write("Library/Caches/com.example.helper/x", "x")
        let helperItem = item([target(fx, "Applications/Helper.app", scope: fx.path("Applications")), related("Library/Caches/com.example.helper")],
                              bundleID: "com.example.helper", app: "Applications/Helper.app")
        let report = try await executor().execute(plan([helperItem]))
        #expect(FileStat.exists(fx.path("Applications/Helper.app")))
        #expect(FileStat.exists(fx.path("Library/Caches/com.example.helper")))
        #expect(report.outcomes.first?.state == .skipped)
        #expect(AppBundleInspector.inspect(fx.path("Applications/Helper.app"))?.blockers.isEmpty == false)
    }

    @Test func relatedFilesNeverMoveWithoutTheApp() async throws {
        // The app is not listed first, so nothing in the item may move.
        let report = try await executor().execute(plan([item([related("Library/Caches/com.example.foo"), appTarget])]))
        #expect(FileStat.exists(fx.path("Library/Caches/com.example.foo")))
        #expect(FileStat.exists(fx.path("Applications/Foo.app")))
        #expect(report.outcomes.first?.movedCount == 0)
    }

    @Test func aReplacedBundleIsLeftInPlace() async throws {
        let reviewed = appTarget
        let plist: [String: Any] = ["CFBundleIdentifier": "com.example.impostor", "CFBundleName": "Foo"]
        try fx.write("Applications/Foo.app/Contents/Info.plist", try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0))
        _ = try await executor().execute(plan([item([reviewed, related("Library/Caches/com.example.foo")])]))
        #expect(FileStat.exists(fx.path("Applications/Foo.app")))
        #expect(FileStat.exists(fx.path("Library/Caches/com.example.foo")))
    }

    @Test func runningAppsAppleAppsAndItselfAreRefused() async throws {
        let running = try executor(owners: FakeOwners(running: ["com.example.foo": "Foo"]))
        let busy = await running.execute(plan([item([appTarget])]))
        #expect(busy.outcomes.first?.state == .skipped)
        #expect(FileStat.exists(fx.path("Applications/Foo.app")))

        #expect(!scope.mayRemoveApp(bundleID: "com.apple.Safari"))
        #expect(!scope.mayRemoveApp(bundleID: "com.example.ClearSpace"))
        let noScope = try await executor(withScope: false).execute(plan([item([appTarget])]))
        #expect(noScope.outcomes.first?.messages == ["This location is protected."])
        #expect(FileStat.exists(fx.path("Applications/Foo.app")))
    }

    @Test func scopeOnlyAllowsExactPaths() {
        #expect(scope.isAppBundleLocation(fx.path("Applications/Foo.app")))
        #expect(scope.isAppBundleLocation(fx.path("Applications/Utilities/Foo.app")))
        #expect(!scope.isAppBundleLocation(fx.path("Applications/a/b/Foo.app")))
        #expect(!scope.isAppBundleLocation(fx.path("Downloads/Foo.app")))
        #expect(scope.relatedGroup(of: fx.path("Library/Preferences/ByHost/com.example.foo.0A1B-2C3D.plist"), bundleID: "com.example.foo") == .appOwned)
        #expect(scope.relatedGroup(of: fx.path("Library/Preferences/ByHost/com.example.foo.evil/x.plist"), bundleID: "com.example.foo") == nil)
        #expect(scope.relatedGroup(of: fx.path("Library/Containers/com.example.foo"), bundleID: "com.example.foo") == nil)
        #expect(scope.relatedLocations(bundleID: "com.apple.Safari").isEmpty)
        // App removal reaches the application folders and Preferences; nothing else that is protected.
        #expect(policy.mayModifyForAppRemoval(fx.path("Library/Preferences/com.example.foo.plist")))
        #expect(!policy.mayModifyForAppRemoval(fx.path("Library/Containers/com.example.foo")))
        #expect(!policy.mayModify(fx.path("Library/Preferences/com.example.foo.plist")))
    }

    @Test func inventoryFindsAppsAndLeftovers() throws {
        try fx.write("Library/Caches/com.gone.app/data", randomData(5_000))
        try fx.write("Library/Caches/com.example.foo.helper/data", randomData(5_000))
        try fx.write("Library/Caches/com.apple.Something/data", randomData(5_000))
        try fx.write("Library/Preferences/com.gone.app.plist", "x")
        let inventory = AppInventory(scope: scope, installed: FakeApps(names: ["com.example.other": "Other"]))
        let apps = inventory.discoverApps()
        #expect(apps.map(\.bundleID) == ["com.example.foo"])
        #expect(Set(apps[0].related.map(\.group)) == [.appOwned, .appData])
        let leftovers = inventory.leftovers(knownApps: apps, reservedNames: [])
        #expect(Set(leftovers.map(\.bundleID)) == ["com.gone.app"])
        #expect(leftovers.count == 2)
    }
}

@Suite("Project build folders")
struct ProjectArtifactTests {
    @Test func aRuleNeedsItsMarkerFile() throws {
        let fx = try Fixture()
        try fx.write("Code/web/package.json", "{}")
        try fx.write("Code/web/node_modules/x/index.js", randomData(2_000))
        try fx.write("Code/loose/node_modules/x/index.js", randomData(2_000))
        try fx.write("Code/app/build/out.o", randomData(2_000))
        try fx.write("Code/ios/App.xcodeproj/project.pbxproj", "x")
        try fx.write("Code/ios/DerivedData/Build/x", randomData(2_000))
        #expect(FolderInspection.projectArtifactRule(forFolder: fx.path("Code/web/node_modules"))?.id == "npm-node-modules")
        #expect(FolderInspection.projectArtifactRule(forFolder: fx.path("Code/loose/node_modules")) == nil)
        #expect(FolderInspection.projectArtifactRule(forFolder: fx.path("Code/app/build")) == nil, "a generic name needs a Gradle file")
        #expect(FolderInspection.projectArtifactRule(forFolder: fx.path("Code/ios/DerivedData"))?.id == "xcode-local-deriveddata")
    }

    @Test func finderAndExecutorAgree() async throws {
        let fx = try Fixture()
        try fx.write("Code/web/package.json", "{}")
        try fx.write("Code/web/src/app.js", "code")
        try fx.write("Code/web/node_modules/lib/index.js", randomData(200_000))
        try fx.write("Code/swift/Package.swift", "// swift-tools-version")
        try fx.write("Code/swift/.build/debug/app", randomData(200_000, seed: 2))
        let request = ScanRequest(locations: [ScanLocation(path: fx.path("Code"), displayName: "Code")], includeAppCaches: false,
                                  contentAnalysis: false, policy: fx.policy, downloadsPath: fx.path("Downloads"))
        let (core, _) = await runScan(request)
        let artifacts = ProjectArtifactFinder.find(in: try #require(core).roots, policy: fx.policy, minimumSize: 0)
        #expect(Set(artifacts.map(\.rule.id)) == ["npm-node-modules", "swiftpm-build"])
        #expect(!artifacts.contains { $0.path.hasSuffix("/src") })

        let npm = try #require(artifacts.first { $0.rule.id == "npm-node-modules" })
        let swift = try #require(artifacts.first { $0.rule.id == "swiftpm-build" })
        func item(_ artifact: ProjectArtifact) -> PlanItem {
            PlanItem(id: artifact.path, section: .developer, title: artifact.projectName, subtitle: "",
                     targets: [PlanTarget(path: artifact.path, snapshot: artifact.snapshot, scopeRoot: artifact.scopeRoot)],
                     reason: .projectArtifact(ruleID: artifact.rule.id, ruleVersion: artifact.rule.version))
        }
        // The marker disappears before cleanup: the folder is no longer a recognized build folder.
        try FileManager.default.removeItem(atPath: fx.path("Code/swift/Package.swift"))
        let executor = CleanupExecutor(fileSystem: try FixtureTrash(fixture: fx), journal: try JournalStore(), policy: fx.policy,
                                       owners: NoOwnersRunning(), ruleRoots: [])
        let report = await executor.execute(PlanBuilder(ruleCatalogVersion: 1).build([item(npm), item(swift)]))
        #expect(!FileStat.exists(npm.path))
        #expect(FileStat.exists(swift.path))
        #expect(FileStat.exists(fx.path("Code/web/src/app.js")))
        #expect(report.outcomes.first { $0.id == swift.path }?.messages == ["This location is protected."])
    }
}

@Suite("Identical folders")
struct DuplicateFolderTests {
    func setUp() throws -> (Fixture, [FileRecord]) {
        let fx = try Fixture()
        for (name, seed) in [("a.jpg", 1), ("b.jpg", 2), ("sub/c.jpg", 3)] {
            try fx.write("Photos/Trip/\(name)", randomData(30_000, seed: UInt8(seed)))
            try fx.write("Backup/Trip/\(name)", randomData(30_000, seed: UInt8(seed)))
        }
        let files = ["Photos/Trip/a.jpg", "Photos/Trip/b.jpg", "Photos/Trip/sub/c.jpg", "Backup/Trip/a.jpg", "Backup/Trip/b.jpg",
                     "Backup/Trip/sub/c.jpg"].map { record(fx, $0, root: fx.path($0.hasPrefix("Photos") ? "Photos" : "Backup")) }
        return (fx, files)
    }

    @Test func findsWholeFolderCopiesOnly() throws {
        let (fx, files) = try setUp()
        let groups = DuplicateFinder().findGroups(in: files, cancel: CancellationFlag())
        let pairs = DuplicateFolderFinder().find(groups: groups, cancel: CancellationFlag())
        #expect(pairs.count == 1)
        #expect(Set([pairs[0].a, pairs[0].b]) == [fx.path("Photos/Trip"), fx.path("Backup/Trip")])
        #expect(pairs[0].files.count == 3)

        try fx.write("Backup/Trip/extra.txt", "only here")
        #expect(DuplicateFolderFinder().find(groups: groups, cancel: CancellationFlag()).isEmpty)
    }

    func folderItem(_ fx: Fixture, _ pair: DuplicateFolderPair) -> PlanItem {
        let copy = fx.path("Backup/Trip")
        let keeper = PlanTarget(path: fx.path("Photos/Trip"), snapshot: fx.snapshot("Photos/Trip"), scopeRoot: fx.path("Photos"))
        let fileTargets = pair.files.map { relative in
            PlanTarget(path: copy + "/" + relative, snapshot: fx.snapshot("Backup/Trip/" + relative), scopeRoot: fx.path("Backup"))
        }
        let folder = PlanTarget(path: copy, snapshot: fx.snapshot("Backup/Trip"), scopeRoot: fx.path("Backup"))
        return PlanItem(id: "folder:" + pair.id, section: .duplicates, title: "Trip", subtitle: "", targets: fileTargets + [folder],
                        reason: .duplicateFolder(pairID: pair.id, keeperFolder: keeper, copyFolder: copy))
    }

    @Test func movesTheCopyFolderAndKeepsTheOther() async throws {
        let (fx, files) = try setUp()
        let pair = try #require(DuplicateFolderFinder().find(groups: DuplicateFinder().findGroups(in: files, cancel: CancellationFlag()),
                                                             cancel: CancellationFlag()).first)
        let built = PlanBuilder(ruleCatalogVersion: 1).build([folderItem(fx, pair)])
        #expect(built.items.first?.targets.count == 4, "the folder's own files are not collapsed into the folder")
        let executor = CleanupExecutor(fileSystem: try FixtureTrash(fixture: fx), journal: try JournalStore(), policy: fx.policy,
                                       owners: NoOwnersRunning(), ruleRoots: [])
        let report = await executor.execute(built)
        #expect(report.outcomes.first?.state == .moved)
        #expect(!FileStat.exists(fx.path("Backup/Trip")))
        #expect(FileStat.exists(fx.path("Photos/Trip/sub/c.jpg")))
    }

    @Test func aChangedFileKeepsTheFolder() async throws {
        let (fx, files) = try setUp()
        let pair = try #require(DuplicateFolderFinder().find(groups: DuplicateFinder().findGroups(in: files, cancel: CancellationFlag()),
                                                             cancel: CancellationFlag()).first)
        let item = folderItem(fx, pair)
        // The kept copy changes after review: its counterpart and the folder stay.
        try fx.write("Photos/Trip/b.jpg", randomData(30_000, seed: 9))
        let executor = CleanupExecutor(fileSystem: try FixtureTrash(fixture: fx), journal: try JournalStore(), policy: fx.policy,
                                       owners: NoOwnersRunning(), ruleRoots: [])
        let report = await executor.execute(PlanBuilder(ruleCatalogVersion: 1).build([item]))
        #expect(FileStat.exists(fx.path("Backup/Trip/b.jpg")))
        #expect(FileStat.exists(fx.path("Backup/Trip")))
        #expect(!FileStat.exists(fx.path("Backup/Trip/a.jpg")))
        #expect(report.outcomes.first?.state == .partial)
    }

    @Test func aKeeperInThePlanBlocksTheFolderCopy() throws {
        let (fx, files) = try setUp()
        let pair = try #require(DuplicateFolderFinder().find(groups: DuplicateFinder().findGroups(in: files, cancel: CancellationFlag()),
                                                             cancel: CancellationFlag()).first)
        let keeperFile = PlanItem(id: "file", section: .largeFiles, title: "a", subtitle: "",
                                  targets: [PlanTarget(path: fx.path("Photos/Trip/a.jpg"), snapshot: fx.snapshot("Photos/Trip/a.jpg"),
                                                       scopeRoot: fx.path("Photos"))], reason: .reviewedFile)
        let built = PlanBuilder(ruleCatalogVersion: 1).build([folderItem(fx, pair), keeperFile])
        #expect(built.items.map(\.id) == ["file"])
        #expect(built.conflicts.count == 1)
    }
}
