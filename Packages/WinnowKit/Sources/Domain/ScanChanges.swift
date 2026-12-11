import Foundation

/// A folder or large file whose size on disk changed between two scans.
public struct FolderChange: Sendable, Hashable, Codable, Identifiable {
    public let path: String
    public let name: String
    /// Allocated bytes in the earlier scan; 0 when it did not exist then.
    public let before: Int64
    /// Allocated bytes now; 0 when it is gone.
    public let after: Int64
    public let isFile: Bool

    public init(path: String, name: String, before: Int64, after: Int64, isFile: Bool) {
        self.path = path
        self.name = name
        self.before = before
        self.after = after
        self.isFile = isFile
    }

    public var id: String { path }
    public var delta: Int64 { after - before }
}

/// What changed since an earlier scan of the same locations.
public struct ScanChangeSummary: Sendable, Hashable, Codable {
    public let previousScan: Date
    /// Only locations present in both scans are compared.
    public let comparedLocations: Int
    public let grew: Int64
    public let shrank: Int64
    public let changes: [FolderChange]

    public init(previousScan: Date, comparedLocations: Int, grew: Int64, shrank: Int64, changes: [FolderChange]) {
        self.previousScan = previousScan
        self.comparedLocations = comparedLocations
        self.grew = grew
        self.shrank = shrank
        self.changes = changes
    }
}

public enum ScanComparison {
    /// Compares two scans folder by folder and returns the most specific places that explain the
    /// change: a folder is listed only when no single folder inside it accounts for most of its change.
    /// Read-only and approximate: small files are summarized, so tiny changes are not listed.
    public static func compare(previous: [TreeNode], current: [TreeNode], previousScan: Date,
                               minimumDelta: Int64 = 50_000_000, limit: Int = 12) -> ScanChangeSummary {
        let previousRoots = Dictionary(previous.compactMap { node in node.path.map { ($0, node) } }, uniquingKeysWith: { a, _ in a })
        var before: [String: (size: Int64, isFile: Bool, name: String)] = [:]
        var after: [String: (size: Int64, isFile: Bool, name: String)] = [:]
        var compared = 0
        var grew: Int64 = 0
        var shrank: Int64 = 0
        for root in current {
            guard let path = root.path, let old = previousRoots[path] else { continue }
            compared += 1
            let delta = root.allocatedSize - old.allocatedSize
            if delta > 0 { grew += delta } else { shrank -= delta }
            flatten(old, into: &before)
            flatten(root, into: &after)
        }

        var candidates: [FolderChange] = []
        for path in Set(before.keys).union(after.keys) {
            let old = before[path]
            let new = after[path]
            let change = FolderChange(path: path, name: new?.name ?? old?.name ?? PathPolicy.lastComponent(path),
                                      before: old?.size ?? 0, after: new?.size ?? 0, isFile: new?.isFile ?? old?.isFile ?? false)
            if abs(change.delta) >= minimumDelta { candidates.append(change) }
        }
        // Keep the most specific: drop a folder when one candidate inside it explains most of its change.
        let specific = candidates.filter { change in
            !candidates.contains { other in
                other.path != change.path && PathPolicy.isWithin(other.path, change.path)
                    && (other.delta > 0) == (change.delta > 0) && Double(abs(other.delta)) >= 0.8 * Double(abs(change.delta))
            }
        }
        let top = specific.sorted { abs($0.delta) > abs($1.delta) }.prefix(limit)
        return ScanChangeSummary(previousScan: previousScan, comparedLocations: compared, grew: grew, shrank: shrank, changes: Array(top))
    }

    static func flatten(_ node: TreeNode, into map: inout [String: (size: Int64, isFile: Bool, name: String)]) {
        switch node.kind {
        case .folder, .volume, .package, .file:
            if let path = node.path { map[path] = (node.allocatedSize, node.kind == .file, node.name) }
        default:
            return
        }
        for child in node.children { flatten(child, into: &map) }
    }
}
