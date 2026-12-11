import Foundation

/// A folder or drive the user chose to analyze.
public struct ScanLocation: Hashable, Sendable, Codable, Identifiable {
    public let path: String
    public let displayName: String
    public var id: String { path }

    public init(path: String, displayName: String) {
        self.path = path
        self.displayName = displayName
    }
}

public struct ScanRequest: Sendable {
    public let locations: [ScanLocation]
    public let includeAppCaches: Bool
    public let contentAnalysis: Bool
    public let policy: PathPolicy
    public let downloadsPath: String
    /// Evidence for per-app caches. Without it no per-app cache folder is selectable.
    public let installedApps: InstalledAppLookup
    public let largeFileCriteria: LargeFileCriteria

    public init(locations: [ScanLocation], includeAppCaches: Bool, contentAnalysis: Bool, policy: PathPolicy, downloadsPath: String,
                installedApps: InstalledAppLookup = NoInstalledApps(), largeFileCriteria: LargeFileCriteria = .standard) {
        self.locations = locations
        self.includeAppCaches = includeAppCaches
        self.contentAnalysis = contentAnalysis
        self.policy = policy
        self.downloadsPath = downloadsPath
        self.installedApps = installedApps
        self.largeFileCriteria = largeFileCriteria
    }
}

/// Answers which installed app, if any, has exactly a given bundle identifier. Read-only:
/// implementations read bundle metadata and never launch the app.
public protocol InstalledAppLookup: Sendable {
    /// The app's display name when an app with exactly this bundle identifier is installed.
    func appName(forBundleID bundleID: String) -> String?
}

public struct NoInstalledApps: InstalledAppLookup {
    public init() {}
    public func appName(forBundleID bundleID: String) -> String? { nil }
}

/// An ordinary file eligible for analysis (not inside a package, project, or hidden tree).
public struct FileRecord: Hashable, Sendable, Identifiable, Codable {
    public let path: String
    public let snapshot: FileSnapshot
    public let rootPath: String
    public let volumeName: String
    /// Lives in a sync root or is a provider placeholder: sized, never read or cleaned.
    public let isCloudBacked: Bool

    public init(path: String, snapshot: FileSnapshot, rootPath: String, volumeName: String, isCloudBacked: Bool) {
        self.path = path
        self.snapshot = snapshot
        self.rootPath = rootPath
        self.volumeName = volumeName
        self.isCloudBacked = isCloudBacked
    }

    public var id: String { path }
    public var name: String { PathPolicy.lastComponent(path) }
    public var fileExtension: String { (name as NSString).pathExtension.lowercased() }
    public var url: URL { URL(fileURLWithPath: path) }
    public var size: Int64 { snapshot.logicalSize }
    public var parentPath: String { (path as NSString).deletingLastPathComponent }
}

/// Immutable node of the scanned folder tree. Sizes are allocated bytes ("on disk").
public final class TreeNode: Sendable, Identifiable, Hashable, Codable {
    public enum Kind: String, Sendable, Codable {
        case volume, folder, file, package, protectedPackage, smallerItems, outsideScan, otherVolume, unreadable
    }

    public let id: String
    public let name: String
    public let path: String?
    public let kind: Kind
    public let logicalSize: Int64
    public let allocatedSize: Int64
    public let fileCount: Int
    public let modified: Date?
    public let unreadableCount: Int
    public let children: [TreeNode]

    public init(
        id: String, name: String, path: String?, kind: Kind, logicalSize: Int64, allocatedSize: Int64,
        fileCount: Int, modified: Date?, unreadableCount: Int, children: [TreeNode]
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.kind = kind
        self.logicalSize = logicalSize
        self.allocatedSize = allocatedSize
        self.fileCount = fileCount
        self.modified = modified
        self.unreadableCount = unreadableCount
        self.children = children
    }

    public var isDrillable: Bool { (kind == .folder || kind == .volume) && !children.isEmpty }

    enum CodingKeys: String, CodingKey {
        case id, name, path, kind, logicalSize = "l", allocatedSize = "a", fileCount = "n", modified = "m", unreadableCount = "u",
             children = "c"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        path = try c.decodeIfPresent(String.self, forKey: .path)
        kind = try c.decode(Kind.self, forKey: .kind)
        logicalSize = try c.decode(Int64.self, forKey: .logicalSize)
        allocatedSize = try c.decode(Int64.self, forKey: .allocatedSize)
        fileCount = try c.decode(Int.self, forKey: .fileCount)
        modified = try c.decodeIfPresent(Date.self, forKey: .modified)
        unreadableCount = try c.decodeIfPresent(Int.self, forKey: .unreadableCount) ?? 0
        children = try c.decodeIfPresent([TreeNode].self, forKey: .children) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(path, forKey: .path)
        try c.encode(kind, forKey: .kind)
        try c.encode(logicalSize, forKey: .logicalSize)
        try c.encode(allocatedSize, forKey: .allocatedSize)
        try c.encode(fileCount, forKey: .fileCount)
        try c.encodeIfPresent(modified, forKey: .modified)
        if unreadableCount > 0 { try c.encode(unreadableCount, forKey: .unreadableCount) }
        if !children.isEmpty { try c.encode(children, forKey: .children) }
    }

    public static func == (lhs: TreeNode, rhs: TreeNode) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

public enum RootState: String, Sendable, Hashable, Codable {
    case waiting, scanning, done, partial, denied, missing, stopped
    /// Never read by design (network volume, protected location, managed library). Unlike
    /// `denied`, no permission changes this.
    case notScanned
}

public struct RootCoverage: Sendable, Hashable, Identifiable, Codable {
    public let location: ScanLocation
    public var state: RootState
    public var allocatedBytes: Int64
    public var logicalBytes: Int64
    public var files: Int
    public var unreadable: Int
    public var isCloudSynced: Bool
    public var volumeName: String

    public init(location: ScanLocation, state: RootState = .waiting, allocatedBytes: Int64 = 0, logicalBytes: Int64 = 0,
                files: Int = 0, unreadable: Int = 0, isCloudSynced: Bool = false, volumeName: String = "") {
        self.location = location
        self.state = state
        self.allocatedBytes = allocatedBytes
        self.logicalBytes = logicalBytes
        self.files = files
        self.unreadable = unreadable
        self.isCloudSynced = isCloudSynced
        self.volumeName = volumeName
    }

    public var id: String { location.id }
}

public struct RootScanResult: Sendable, Codable {
    public let coverage: RootCoverage
    public let tree: TreeNode
    public let files: [FileRecord]

    public init(coverage: RootCoverage, tree: TreeNode, files: [FileRecord]) {
        self.coverage = coverage
        self.tree = tree
        self.files = files
    }
}

public struct VolumeInfo: Sendable, Hashable, Codable {
    public let name: String
    public let mountPath: String
    public let totalCapacity: Int64
    public let availableCapacity: Int64
    public let isRemovable: Bool
    public let isInternal: Bool

    public init(name: String, mountPath: String, totalCapacity: Int64, availableCapacity: Int64, isRemovable: Bool, isInternal: Bool) {
        self.name = name
        self.mountPath = mountPath
        self.totalCapacity = totalCapacity
        self.availableCapacity = availableCapacity
        self.isRemovable = isRemovable
        self.isInternal = isInternal
    }

    public var usedCapacity: Int64 { max(0, totalCapacity - availableCapacity) }
    public var usedFraction: Double { totalCapacity > 0 ? Double(usedCapacity) / Double(totalCapacity) : 0 }
    /// Below 10% or 15 GB free.
    public var isLow: Bool { totalCapacity > 0 && (Double(availableCapacity) / Double(totalCapacity) < 0.10 || availableCapacity < 15_000_000_000) }
}
