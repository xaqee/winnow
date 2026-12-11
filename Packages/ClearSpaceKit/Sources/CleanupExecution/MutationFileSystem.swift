import Darwin
import Domain
import FileAccess
import Foundation

/// The only filesystem mutations this product performs: move to Trash, and move back.
/// There is deliberately no delete operation.
public protocol MutationFileSystem: Sendable {
    /// Moves an item to the Trash and returns the path it actually landed at.
    func moveToTrash(_ path: String) throws -> String
    /// Moves an item without ever replacing an existing destination.
    func moveWithoutReplacing(_ source: String, to destination: String) throws
}

public enum MutationError: Error, Sendable, Equatable {
    case trashUnavailable
    case destinationExists
    case posix(Int32)
}

public struct TrashFileSystem: MutationFileSystem {
    public init() {}

    public func moveToTrash(_ path: String) throws -> String {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)
        guard let url = resulting as URL? else { throw MutationError.trashUnavailable }
        return url.path
    }

    public func moveWithoutReplacing(_ source: String, to destination: String) throws {
        if renamex_np(source, destination, UInt32(RENAME_EXCL)) == 0 { return }
        let code = errno
        if code == EEXIST { throw MutationError.destinationExists }
        guard code == EXDEV else { throw MutationError.posix(code) }
        // Cross-volume restore: copy-then-remove through Foundation, which refuses existing destinations.
        guard !FileStat.exists(destination) else { throw MutationError.destinationExists }
        try FileManager.default.moveItem(atPath: source, toPath: destination)
    }
}

/// Reports which owning apps are running. Inability to tell must be reported as running.
public protocol OwnerActivityChecking: Sendable {
    func runningOwners(_ bundleIDs: [String]) async -> [String]
}

public struct NoOwnersRunning: OwnerActivityChecking {
    public init() {}
    public func runningOwners(_ bundleIDs: [String]) async -> [String] { [] }
}
