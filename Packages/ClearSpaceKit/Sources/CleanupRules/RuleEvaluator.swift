import Domain
import FileAccess
import Foundation

/// Measures rule locations and freezes the membership a user will review. Read-only.
public struct RuleEvaluator: Sendable {
    public let home: String
    public let rules: [CleanupRule]
    public let policy: PathPolicy
    /// Bundle-identifier evidence for per-app cache folders.
    public let apps: InstalledAppLookup

    public init(home: String, rules: [CleanupRule] = RuleCatalog.rules, policy: PathPolicy, apps: InstalledAppLookup = NoInstalledApps()) {
        self.home = home
        self.rules = rules
        self.policy = policy
        self.apps = apps
    }

    public func evaluate(cancel: CancellationFlag, now: Date = Date()) -> [CacheFinding] {
        var findings: [CacheFinding] = []
        for rule in rules {
            if cancel.isCancelled { break }
            findings += evaluate(rule, cancel: cancel, now: now)
        }
        return findings
    }

    public func evaluate(_ rule: CleanupRule, cancel: CancellationFlag, now: Date = Date()) -> [CacheFinding] {
        let root = rule.resolvedRoot(home: home)
        // The rule root itself must be a real directory, not a symlink to somewhere else.
        guard case let .success(rootSnapshot) = FileStat.snapshot(atPath: root), rootSnapshot.kind == .directory,
              !policy.isExcluded(root) else { return [] }

        switch rule.strategy {
        case let .contents(subpaths):
            var members: [RuleMember] = []
            var totals = Totals()
            for subpath in subpaths {
                let folder = subpath.isEmpty ? root : root + "/" + subpath
                guard FileStat.validateAncestry(of: folder + "/x", within: root) == nil,
                      case let .success(snap) = FileStat.snapshot(atPath: folder), snap.kind == .directory else { continue }
                members += contentsMembers(of: folder, totals: &totals, cancel: cancel)
            }
            guard totals.allocated > 0 else { return [] }
            return [CacheFinding(id: rule.id, rule: rule, title: rule.name, ruleRoot: root, location: root, logicalSize: totals.logical,
                                 allocatedSize: totals.allocated, itemCount: totals.files, newestModification: totals.newest, members: members)]

        case .perAppFolders:
            return perAppFindings(rule, root: root, cancel: cancel)

        case let .namedSubfolders(names):
            var members: [RuleMember] = []
            var totals = Totals()
            for name in names {
                let path = root + "/" + name
                guard case let .success(snap) = FileStat.snapshot(atPath: path), snap.kind == .directory else { continue }
                let measured = measure(Child(path: path, snapshot: snap), cancel: cancel)
                totals.add(measured)
                members.append(RuleMember(path: path, snapshot: snap, allowedRoot: root, logicalSize: measured.logical))
            }
            guard totals.allocated > 0 else { return [] }
            return [CacheFinding(id: rule.id, rule: rule, title: rule.name, ruleRoot: root, location: root, logicalSize: totals.logical,
                                 allocatedSize: totals.allocated, itemCount: totals.files, newestModification: totals.newest, members: members)]

        case .eachSubfolder:
            return children(of: root).compactMap { child in
                guard child.snapshot.kind == .directory else { return nil }
                let measured = measure(child, cancel: cancel)
                guard measured.allocated > 0 else { return nil }
                return CacheFinding(
                    id: rule.id + ":" + PathPolicy.lastComponent(child.path), rule: rule,
                    title: Self.friendlySubfolderName(PathPolicy.lastComponent(child.path), rule: rule), ruleRoot: root,
                    location: child.path, logicalSize: measured.logical, allocatedSize: measured.allocated, itemCount: measured.files,
                    newestModification: measured.newest, members: [RuleMember(path: child.path, snapshot: child.snapshot, allowedRoot: root, logicalSize: measured.logical)]
                )
            }

        case let .filesOlderThan(days):
            let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
            var members: [RuleMember] = []
            var logical: Int64 = 0, allocated: Int64 = 0
            var newest: Date?
            _ = TreeWalker.walk(root: root, cancel: cancel) { entry in
                if entry.event == .enterDirectory, entry.level > 0, policy.shouldSkipScanning(entry.path) { return .skipChildren }
                guard entry.event == .file, let snap = entry.snapshot, snap.modified < cutoff, snap.linkCount == 1 else { return .proceed }
                members.append(RuleMember(path: entry.path, snapshot: snap, allowedRoot: root))
                logical += snap.logicalSize
                allocated += snap.allocatedSize
                newest = latest(newest, snap.modified)
                return .proceed
            }
            guard !members.isEmpty else { return [] }
            return [CacheFinding(id: rule.id, rule: rule, title: rule.name, ruleRoot: root, location: root, logicalSize: logical,
                                 allocatedSize: allocated, itemCount: members.count, newestModification: newest, members: members)]

        case .reportOnly:
            var totals = Totals()
            let folders = breakdown(children(of: root), totals: &totals, cancel: cancel)
            guard totals.allocated > 0 else { return [] }
            return [CacheFinding(id: rule.id, rule: rule, title: rule.name, ruleRoot: root, location: root, logicalSize: totals.logical,
                                 allocatedSize: totals.allocated, itemCount: totals.files, newestModification: totals.newest, members: [],
                                 breakdown: folders)]
        }
    }

    /// Splits a per-app parent such as ~/Library/Caches. A subfolder is selectable only when an
    /// installed app has exactly its name as bundle identifier; its children become members and
    /// the folder stays. Apple-named and unidentified subfolders are totalled, never selectable.
    /// Subfolders another rule claims are left to that rule.
    func perAppFindings(_ rule: CleanupRule, root: String, cancel: CancellationFlag) -> [CacheFinding] {
        let reserved = RuleCatalog.reservedNames(under: root, rules: rules, home: home)
        var findings: [CacheFinding] = []
        var apple: [Child] = [], unidentified: [Child] = []
        for child in children(of: root) {
            if cancel.isCancelled { break }
            let name = PathPolicy.lastComponent(child.path)
            guard !reserved.contains(name.lowercased()), !policy.shouldSkipScanning(child.path) else { continue }
            guard child.snapshot.kind == .directory, BundleIdentifier.isThirdParty(name), let appName = apps.appName(forBundleID: name) else {
                if BundleIdentifier.isApple(name) { apple.append(child) } else { unidentified.append(child) }
                continue
            }
            var totals = Totals()
            let members = contentsMembers(of: child.path, totals: &totals, cancel: cancel)
            guard totals.allocated > 0 else { continue }
            let appRule = RuleCatalog.perAppRule(from: rule, bundleID: name, appName: appName)
            findings.append(CacheFinding(
                id: rule.id + ":" + name, rule: appRule, title: appRule.name, ruleRoot: child.path, location: child.path,
                logicalSize: totals.logical, allocatedSize: totals.allocated, itemCount: totals.files,
                newestModification: totals.newest, members: members
            ))
        }
        findings.sort { $0.allocatedSize > $1.allocatedSize }
        for (summary, group) in [(RuleCatalog.appleCachesRule(from: rule), apple), (RuleCatalog.unidentifiedCachesRule(from: rule), unidentified)] {
            var totals = Totals()
            let folders = breakdown(group, totals: &totals, cancel: cancel)
            guard totals.allocated > 0 else { continue }
            findings.append(CacheFinding(id: summary.id, rule: summary, title: summary.name, ruleRoot: root, location: root,
                                         logicalSize: totals.logical, allocatedSize: totals.allocated, itemCount: totals.files,
                                         newestModification: totals.newest, members: [], breakdown: folders))
        }
        return findings
    }

    /// Each immediate child of `folder` as one frozen member, measured into `totals`.
    func contentsMembers(of folder: String, totals: inout Totals, cancel: CancellationFlag) -> [RuleMember] {
        children(of: folder).map { child in
            let measured = measure(child, cancel: cancel)
            totals.add(measured)
            return RuleMember(path: child.path, snapshot: child.snapshot, allowedRoot: folder, logicalSize: measured.logical)
        }
    }

    /// Measures each child on its own, so a locked finding can show what it holds, largest first.
    func breakdown(_ children: [Child], totals: inout Totals, cancel: CancellationFlag) -> [CacheFolder] {
        children.compactMap { child in
            let measured = measure(child, cancel: cancel)
            totals.add(measured)
            guard measured.allocated > 0 || measured.unreadable > 0 else { return nil }
            return CacheFolder(path: child.path, allocatedSize: measured.allocated, newestModification: measured.newest,
                               isPartlyUnreadable: measured.unreadable > 0)
        }.sorted { $0.allocatedSize > $1.allocatedSize }
    }

    struct Totals {
        var logical: Int64 = 0
        var allocated: Int64 = 0
        var files = 0
        var newest: Date?

        mutating func add(_ measured: (logical: Int64, allocated: Int64, files: Int, newest: Date?, unreadable: Int)) {
            logical += measured.logical
            allocated += measured.allocated
            files += measured.files
            if let date = measured.newest, newest.map({ date > $0 }) ?? true { newest = date }
        }
    }

    struct Child {
        let path: String
        let snapshot: FileSnapshot
    }

    func children(of folder: String) -> [Child] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return [] }
        return names.sorted().compactMap { name in
            let path = folder + "/" + name
            guard case let .success(snap) = FileStat.snapshot(atPath: path), snap.kind == .file || snap.kind == .directory else { return nil }
            return Child(path: path, snapshot: snap)
        }
    }

    func measure(_ child: Child, cancel: CancellationFlag) -> (logical: Int64, allocated: Int64, files: Int, newest: Date?, unreadable: Int) {
        if child.snapshot.kind == .file {
            return (child.snapshot.logicalSize, child.snapshot.allocatedSize, 1, child.snapshot.modified, 0)
        }
        return TreeWalker.measure(path: child.path, cancel: cancel)
    }

    func latest(_ a: Date?, _ b: Date?) -> Date? {
        switch (a, b) {
        case let (a?, b?): max(a, b)
        default: a ?? b
        }
    }

    /// "MyApp-abcdefghijk" → "MyApp"; device support versions are kept as-is.
    static func friendlySubfolderName(_ name: String, rule: CleanupRule) -> String {
        if rule.id == "xcode.deriveddata" {
            if name == "ModuleCache.noindex" { return String(localized: "Shared module cache") }
            if let dash = name.lastIndex(of: "-"), name.distance(from: dash, to: name.endIndex) > 20 {
                return String(name[..<dash])
            }
        }
        if rule.id.hasPrefix("xcode.devicesupport") {
            return name.components(separatedBy: " (").first.map { String(localized: "\(rule.name.replacingOccurrences(of: " device support", with: "")) \($0)") } ?? name
        }
        return name
    }
}
