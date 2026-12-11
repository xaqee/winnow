import CleanupRules
import Domain
import DuplicateEngine
import FileAccess
import Foundation
import ScanEngine

extension AppModel {
    // MARK: Applications

    /// Reads the application folders. Read-only and off the main thread; never launches an app.
    func loadApps() {
        guard !appsLoading else { return }
        appsLoading = true
        let inventory = AppInventory(scope: services.appScope, installed: services.installedApps) { path in
            NSMetadataItem(url: URL(fileURLWithPath: path))?.value(forAttribute: "kMDItemLastUsedDate") as? Date
        }
        let reserved = RuleCatalog.ruleRoots(home: services.home).reservedNames
        Task {
            let (found, left) = await Task.detached(priority: .userInitiated) {
                let apps = inventory.discoverApps()
                return (apps, inventory.leftovers(knownApps: apps, reservedNames: reserved))
            }.value
            apps = found
            leftovers = left
            appsLoading = false
            appsLoaded = true
            if selectedAppID == nil || !found.contains(where: { $0.id == selectedAppID }) { selectedAppID = found.first?.id }
            // Items for apps that are gone or changed leave the plan.
            plan.removeAll { item in
                guard case let .appRemoval(bundleID, _, path) = item.reason else { return false }
                return !found.contains { $0.bundleID == bundleID && $0.path == path && $0.isRemovable }
            }
            refreshRunningApps()
        }
    }

    var visibleApps: [InstalledApp] {
        apps.filter { matchesSearch(text: $0.name) || matchesSearch($0.path) || matchesSearch(text: $0.bundleID) }
    }

    var selectedApp: InstalledApp? { apps.first { $0.id == selectedAppID } }

    func appItemID(_ app: InstalledApp) -> String { "app:\(app.bundleID)" }

    /// What is chosen for an app: its own caches, logs and settings by default; app data only when ticked.
    func includes(for app: InstalledApp) -> Set<String> {
        appIncludes[app.bundleID] ?? Set(app.related.filter { $0.group == .appOwned }.map(\.path))
    }

    func appItem(_ app: InstalledApp) -> PlanItem? {
        guard app.isRemovable, let root = services.appScope.scopeRoot(forApp: app.path) else { return nil }
        let include = includes(for: app)
        let bundle = PlanTarget(path: app.path, snapshot: app.snapshot, scopeRoot: root, contentSize: app.bundleSize)
        let related = app.related.filter { include.contains($0.path) }.map {
            PlanTarget(path: $0.path, snapshot: $0.snapshot, scopeRoot: services.appScope.relatedScopeRoot, contentSize: $0.logicalSize)
        }
        let extra = related.isEmpty ? "" : String(localized: " and \(Fmt.count("^[\(related.count) related item](inflect: true)"))")
        return PlanItem(id: appItemID(app), section: .apps, title: app.name, subtitle: String(localized: "App\(extra)"),
                        targets: [bundle] + related, reason: .appRemoval(bundleID: app.bundleID, appName: app.name, appPath: app.path))
    }

    func setAppInPlan(_ app: InstalledApp, _ included: Bool) {
        removeFromPlan(appItemID(app))
        if included, let item = appItem(app) { addToPlan(item) }
    }

    func setRelated(_ path: String, of app: InstalledApp, included: Bool) {
        var include = includes(for: app)
        if included { include.insert(path) } else { include.remove(path) }
        appIncludes[app.bundleID] = include
        // Keep a planned item in step with the choices.
        if isInPlan(appItemID(app)) { setAppInPlan(app, true) }
    }

    var leftoverSize: Int64 { leftovers.reduce(0) { $0 + $1.allocatedSize } }

    // MARK: Developer

    func findProjectArtifacts() {
        guard let core else {
            projectArtifacts = []
            return
        }
        let roots = core.roots
        let policy = services.policy()
        let finishedAt = core.finishedAt
        Task {
            let found = await Task.detached(priority: .utility) { ProjectArtifactFinder.find(in: roots, policy: policy) }.value
            guard self.core?.finishedAt == finishedAt else { return }
            projectArtifacts = found
        }
    }

    var visibleArtifacts: [ProjectArtifact] {
        projectArtifacts.filter { !removedPaths.contains($0.path) && (matchesSearch($0.path) || matchesSearch(text: $0.rule.tool)) }
    }

    func artifactItem(_ artifact: ProjectArtifact) -> PlanItem {
        PlanItem(id: "artifact:\(artifact.path)", section: .developer, title: "\(artifact.projectName) · \(artifact.rule.folderName)",
                 subtitle: Fmt.path(artifact.path),
                 targets: [PlanTarget(path: artifact.path, snapshot: artifact.snapshot, scopeRoot: artifact.scopeRoot,
                                      contentSize: artifact.logicalSize)],
                 reason: .projectArtifact(ruleID: artifact.rule.id, ruleVersion: artifact.rule.version))
    }

    var developerFindings: [CacheFinding] { findings(for: .developer) }

    // MARK: Folder copies

    var folderPairs: [DuplicateFolderPair] {
        (core?.duplicateFolders ?? []).filter { pair in
            !removedPaths.contains(where: { PathPolicy.isWithin($0, pair.a) || PathPolicy.isWithin($0, pair.b) })
                && (matchesSearch(pair.a) || matchesSearch(pair.b))
        }
    }

    func folderKeeper(_ pair: DuplicateFolderPair) -> String {
        folderKeepers[pair.id] ?? Self.suggestedFolderKeeper(pair, home: services.home)
    }

    /// A suggestion only: avoid keeping the copy that sits under a backup, copy or old folder, or in
    /// Downloads or Desktop; otherwise keep the shallower one.
    static func suggestedFolderKeeper(_ pair: DuplicateFolderPair, home: String) -> String {
        func score(_ path: String) -> Double {
            var score = 0.0
            let names = path.split(separator: "/").map { $0.lowercased() }
            if names.contains(where: { $0.hasPrefix("backup") || $0.contains("copy") || $0 == "old" || $0.hasPrefix("archive") }) { score -= 2 }
            if [home + "/Downloads", home + "/Desktop"].contains(where: { PathPolicy.isWithin(path, $0) }) { score -= 1 }
            return score - Double(names.count) * 0.01
        }
        return score(pair.b) > score(pair.a) ? pair.b : pair.a
    }

    func folderItemID(_ pair: DuplicateFolderPair) -> String { "folder:\(pair.id)" }

    /// Every file of the folder that goes, each checked against its twin before it moves, then the
    /// emptied folder itself. Nil when a file changed since the scan.
    func folderItem(_ pair: DuplicateFolderPair) -> PlanItem? {
        let keep = folderKeeper(pair)
        let copy = keep == pair.a ? pair.b : pair.a
        let keepRoot = keep == pair.a ? pair.aRoot : pair.bRoot
        let copyRoot = keep == pair.a ? pair.bRoot : pair.aRoot
        guard case let .success(keepSnapshot) = FileStat.snapshot(atPath: keep),
              case let .success(copySnapshot) = FileStat.snapshot(atPath: copy) else { return nil }
        var targets: [PlanTarget] = []
        for relative in pair.files {
            guard case let .success(snapshot) = FileStat.snapshot(atPath: copy + "/" + relative), snapshot.kind == .file,
                  snapshot.modified <= pair.verifiedAt else { return nil }
            targets.append(PlanTarget(path: copy + "/" + relative, snapshot: snapshot, scopeRoot: copyRoot))
        }
        targets.append(PlanTarget(path: copy, snapshot: copySnapshot, scopeRoot: copyRoot, contentSize: 0))
        return PlanItem(id: folderItemID(pair), section: .duplicates, title: PathPolicy.lastComponent(copy) + String(localized: " (folder)"),
                        subtitle: Fmt.path(copy), targets: targets,
                        reason: .duplicateFolder(pairID: pair.id, keeperFolder: PlanTarget(path: keep, snapshot: keepSnapshot, scopeRoot: keepRoot),
                                                 copyFolder: copy))
    }

    func setFolderCopy(_ pair: DuplicateFolderPair, inPlan: Bool) {
        removeFromPlan(folderItemID(pair))
        guard inPlan else { return }
        if let item = folderItem(pair) {
            addToPlan(item)
        } else {
            showToast(String(localized: "Files in this folder changed since the scan. Refresh to compare again."))
        }
    }

    func chooseFolderKeeper(_ path: String, in pair: DuplicateFolderPair) {
        let wasPlanned = isInPlan(folderItemID(pair))
        folderKeepers[pair.id] = path
        if wasPlanned { setFolderCopy(pair, inPlan: true) }
    }

    // MARK: Storage macOS and other apps manage

    /// Space the app can explain but must not clean itself. Computed once per scan, off the main thread.
    func computeManagedStorage() {
        let roots = core?.roots ?? []
        let finishedAt = core?.finishedAt
        Task {
            let rows = await Task.detached(priority: .utility) { ManagedStorage.rows(roots: roots) }.value
            // A late result from an earlier scan must not replace this one's.
            guard core?.finishedAt == finishedAt else { return }
            managedRows = rows
        }
    }
}

/// One kind of storage macOS or another app manages. Report only.
struct ManagedStorage: Identifiable, Sendable {
    let id: String
    let icon: String
    let title: String
    let size: Int64?
    let detail: String
    let paths: [String]

    static func rows(roots: [RootScanResult]) -> [ManagedStorage] {
        var rows: [ManagedStorage] = []
        if let purgeable = VolumeReader.purgeableBytes(forPath: "/"), purgeable > 1_000_000_000 {
            rows.append(ManagedStorage(id: "purgeable", icon: "clock.arrow.2.circlepath", title: String(localized: "Space macOS can free on its own"), size: purgeable,
                                       detail: String(localized: "Local Time Machine snapshots, iCloud copies and system caches. macOS removes them when space is needed."),
                                       paths: []))
        }
        let vmExtensions: Set<String> = ["vmdk", "vdi", "qcow2", "vhd", "vhdx", "hdd", "utm", "pvm", "vmwarevm", "raw"]
        var disks: [(String, Int64)] = []
        var libraries: [String] = []
        func walk(_ node: TreeNode) {
            if node.kind == .protectedPackage, let path = node.path { libraries.append(path) }
            if let path = node.path, vmExtensions.contains((node.name as NSString).pathExtension.lowercased()), node.allocatedSize >= 500_000_000 {
                disks.append((path, node.allocatedSize))
                return
            }
            node.children.forEach(walk)
        }
        roots.forEach { walk($0.tree) }
        if !disks.isEmpty {
            rows.append(ManagedStorage(id: "vm", icon: "server.rack", title: String(localized: "Virtual machine disks"), size: disks.reduce(0) { $0 + $1.1 },
                                       detail: String(localized: "Remove virtual machines inside UTM, Parallels, VMware or Docker so they clean up after themselves. Mac Cleaner only lists them."),
                                       paths: disks.map(\.0)))
        }
        if !libraries.isEmpty {
            rows.append(ManagedStorage(id: "libraries", icon: "photo.on.rectangle", title: String(localized: "Photos and Music libraries"), size: nil,
                                       detail: String(localized: "Never opened. Use Optimize Mac Storage in Photos, or the app’s own tools, to make them smaller."),
                                       paths: libraries))
        }
        rows.append(ManagedStorage(id: "backups", icon: "iphone", title: String(localized: "iPhone and iPad backups"), size: nil,
                                   detail: String(localized: "Not measured: macOS protects them. In Finder, select your device and choose Manage Backups."), paths: []))
        rows.append(ManagedStorage(id: "mail", icon: "envelope", title: String(localized: "Mail and Messages attachments"), size: nil,
                                   detail: String(localized: "Not scanned, to keep them private. Manage them in Storage settings or in each app."), paths: []))
        return rows
    }
}
