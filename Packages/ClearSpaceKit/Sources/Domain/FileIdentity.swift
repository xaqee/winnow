import Foundation

/// Device plus inode. Identifiers can be reused by the filesystem, so an identity is
/// evidence that two observations describe the same object, never authority on its own.
public struct FileIdentity: Hashable, Sendable, Codable {
    public let device: Int64
    public let inode: UInt64

    public init(device: Int64, inode: UInt64) {
        self.device = device
        self.inode = inode
    }
}

public enum EntryKind: String, Sendable, Codable {
    case file, directory, symlink, other
}

/// Metadata captured with `lstat` at one moment. Used to detect change between scan,
/// review and execution.
public struct FileSnapshot: Hashable, Sendable, Codable {
    public let identity: FileIdentity
    public let kind: EntryKind
    public let logicalSize: Int64
    public let allocatedSize: Int64
    public let modified: Date
    public let created: Date?
    public let linkCount: Int
    public let flags: UInt32

    public init(
        identity: FileIdentity, kind: EntryKind, logicalSize: Int64, allocatedSize: Int64,
        modified: Date, created: Date?, linkCount: Int, flags: UInt32
    ) {
        self.identity = identity
        self.kind = kind
        self.logicalSize = logicalSize
        self.allocatedSize = allocatedSize
        self.modified = modified
        self.created = created
        self.linkCount = linkCount
        self.flags = flags
    }

    /// Whether a fresh observation still describes the object captured here.
    /// Directories change size and timestamps as their children change, so only
    /// identity and type are compared for them.
    public func stillDescribes(_ current: FileSnapshot) -> Bool {
        guard identity == current.identity, kind == current.kind else { return false }
        if kind == .directory { return true }
        return logicalSize == current.logicalSize && modified == current.modified
    }

    /// `SF_DATALESS`: a file provider placeholder whose content would download on read.
    public var isDataless: Bool { flags & 0x4000_0000 != 0 }
}
