import Foundation

/// Location rules shared by the scanner, planner and executor. The executor applies
/// these again independently; a plan or index can never widen them.
public struct PathPolicy: Sendable, Hashable {
    public static let version = 1

    public let home: String
    /// Never traversed: private app data, cloud roots, Trash, this app's own data.
    public let neverScan: [String]
    /// Never modified, even when a rule or user selection points at them.
    public let neverModify: [String]
    /// Trees that may only be modified through a reviewed cleanup rule naming the exact root.
    public let ruleOnlyTrees: [String]
    /// User exclusions apply to every scan and every cleanup route.
    public let exclusions: [String]

    public init(home: String, neverScan: [String], neverModify: [String], ruleOnlyTrees: [String], exclusions: [String]) {
        self.home = home
        self.neverScan = neverScan
        self.neverModify = neverModify
        self.ruleOnlyTrees = ruleOnlyTrees
        self.exclusions = exclusions
    }

    public static func standard(home: String, appDataPaths: [String], exclusions: [String] = []) -> PathPolicy {
        let lib = home + "/Library"
        let neverScan = [
            lib + "/Mail", lib + "/Messages", lib + "/Containers", lib + "/Group Containers",
            lib + "/Mobile Documents", lib + "/CloudStorage", lib + "/Safari", lib + "/Keychains",
            lib + "/Calendars", lib + "/Cookies", lib + "/HomeKit", lib + "/Metadata", lib + "/Biome",
            lib + "/Accounts", lib + "/Suggestions", lib + "/IdentityServices", lib + "/PersonalizationPortrait",
            lib + "/Daemon Containers", lib + "/Autosave Information", lib + "/Photos",
            lib + "/Application Support/AddressBook", lib + "/Application Support/CallHistoryDB",
            lib + "/Application Support/MobileSync", lib + "/Application Support/com.apple.TCC",
            lib + "/Application Support/Knowledge", lib + "/Application Support/FileProvider",
            home + "/.Trash", "/System", "/private/etc", "/private/var", "/usr", "/bin", "/sbin", "/dev", "/cores",
        ] + appDataPaths
        let neverModify = neverScan + [
            lib + "/Developer/Xcode/Archives", lib + "/Developer/CoreSimulator/Devices",
            lib + "/Preferences", lib + "/Keychains", "/Library", "/Applications", home + "/Applications",
        ]
        return PathPolicy(
            home: home, neverScan: neverScan, neverModify: neverModify,
            ruleOnlyTrees: [lib, home + "/.npm", home + "/.gradle"], exclusions: exclusions
        )
    }

    public func withExclusions(_ exclusions: [String]) -> PathPolicy {
        PathPolicy(home: home, neverScan: neverScan, neverModify: neverModify, ruleOnlyTrees: ruleOnlyTrees, exclusions: exclusions)
    }

    /// Volume-level system folders that are never content, wherever they appear.
    public static let systemFolderNames: Set<String> = [
        ".Trashes", ".Spotlight-V100", ".fseventsd", ".DocumentRevisions-V100", ".TemporaryItems",
        ".MobileBackups", "Backups.backupdb", ".PKInstallSandboxManager",
    ]

    public func isExcluded(_ path: String) -> Bool {
        exclusions.contains { Self.isWithin(path, $0) }
    }

    public func shouldSkipScanning(_ path: String) -> Bool {
        if Self.systemFolderNames.contains(Self.lastComponent(path)) { return true }
        return isExcluded(path) || neverScan.contains { Self.isWithin(path, $0) }
    }

    /// Whether the executor may move `path` to Trash. Paths in `ruleOnlyTrees` (such as
    /// ~/Library) are allowed only inside the root of the reviewed rule that selected them.
    public func mayModify(_ path: String, ruleRoot: String? = nil) -> Bool {
        if Self.systemFolderNames.contains(Self.lastComponent(path)) { return false }
        if isExcluded(path) || neverModify.contains(where: { Self.isWithin(path, $0) }) { return false }
        if ruleOnlyTrees.contains(where: { Self.isWithin(path, $0) }) {
            guard let ruleRoot else { return false }
            return Self.isWithin(path, ruleRoot) && path != ruleRoot
        }
        return true
    }

    /// Whether app removal may move `path`. App removal reaches the application folders and
    /// ~/Library/Preferences, which no other route may modify, and only through exact paths derived
    /// from a bundle identifier (`AppRemovalScope`). Everything else that is protected stays protected.
    public func mayModifyForAppRemoval(_ path: String) -> Bool {
        if Self.systemFolderNames.contains(Self.lastComponent(path)) || isExcluded(path) { return false }
        let carveOuts: Set<String> = ["/Applications", home + "/Applications", home + "/Library/Preferences"]
        return !neverModify.contains { !carveOuts.contains($0) && Self.isWithin(path, $0) }
    }

    /// Component-aware containment: `/a/bc` is not inside `/a/b`.
    public static func isWithin(_ path: String, _ ancestor: String) -> Bool {
        if ancestor == "/" { return path.hasPrefix("/") }
        return path == ancestor || path.hasPrefix(ancestor.hasSuffix("/") ? ancestor : ancestor + "/")
    }

    public static func lastComponent(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return path }
        return String(path[path.index(after: slash)...])
    }

    /// Removes roots that sit inside other roots so nothing is counted twice.
    public static func collapseNested(_ paths: [String]) -> [String] {
        let sorted = Array(Set(paths)).sorted { $0.count < $1.count }
        var kept: [String] = []
        for path in sorted where !kept.contains(where: { isWithin(path, $0) }) {
            kept.append(path)
        }
        return paths.filter { kept.contains($0) }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}
