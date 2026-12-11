import Darwin
import Domain
import Foundation

public struct WalkEntry {
    public enum Event {
        /// Preorder visit of a directory. Return `.skipChildren` to avoid opening it.
        case enterDirectory
        case leaveDirectory
        /// The directory could not be opened (`errno` in `errorCode`). Replaces `leaveDirectory`.
        case unreadableDirectory
        case file
        case symlink
        case other
        case error
    }

    public let path: String
    public let level: Int
    public let event: Event
    public let snapshot: FileSnapshot?
    public let errorCode: Int32

    public var name: String { PathPolicy.lastComponent(path) }
}

public enum WalkDecision { case proceed, skipChildren }

public enum WalkOutcome: Sendable, Equatable {
    case completed
    case cancelled
    case rootUnavailable(Int32)
}

/// Physical traversal (never follows symlinks, never crosses mount points) built on `fts`.
/// Read-only: it opens directories for listing and stats entries, nothing more.
public enum TreeWalker {
    public static func walk(root: String, cancel: CancellationFlag, visit: (WalkEntry) -> WalkDecision) -> WalkOutcome {
        guard let rootCopy = strdup(root) else { return .rootUnavailable(ENOMEM) }
        defer { free(rootCopy) }
        let argv: [UnsafeMutablePointer<CChar>?] = [rootCopy, nil]
        let handle = argv.withUnsafeBufferPointer { buffer in
            fts_open(buffer.baseAddress, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil)
        }
        guard let fts = handle else { return .rootUnavailable(errno) }
        defer { fts_close(fts) }

        while let entry = fts_read(fts) {
            if cancel.isCancelled { return .cancelled }
            let info = Int32(entry.pointee.fts_info)
            let path = String(cString: entry.pointee.fts_path)
            let level = Int(entry.pointee.fts_level)
            let snapshot: FileSnapshot? = switch info {
            case FTS_NS, FTS_NSOK, FTS_ERR: nil
            default: entry.pointee.fts_statp.map { FileStat.snapshot(from: $0.pointee) }
            }
            let event: WalkEntry.Event = switch info {
            case FTS_D: .enterDirectory
            case FTS_DP: .leaveDirectory
            case FTS_DNR: .unreadableDirectory
            case FTS_F: .file
            case FTS_SL, FTS_SLNONE: .symlink
            case FTS_DC, FTS_DEFAULT: .other
            default: .error
            }
            if level == 0, event == .error || (event == .unreadableDirectory && snapshot == nil) {
                return .rootUnavailable(entry.pointee.fts_errno)
            }
            // A whole walk runs in one block; drain per entry so bridged strings do not pile up.
            let decision = autoreleasepool {
                visit(WalkEntry(path: path, level: level, event: event, snapshot: snapshot, errorCode: entry.pointee.fts_errno))
            }
            if decision == .skipChildren, info == FTS_D {
                fts_set(fts, entry, FTS_SKIP)
            }
        }
        return cancel.isCancelled ? .cancelled : .completed
    }

    /// Total logical and allocated bytes plus newest modification under `path`, counting
    /// hard-linked inodes once. Used for opaque packages and rule locations.
    public static func measure(path: String, cancel: CancellationFlag) -> (logical: Int64, allocated: Int64, files: Int, newest: Date?, unreadable: Int) {
        var logical: Int64 = 0
        var allocated: Int64 = 0
        var files = 0
        var newest: Date?
        var unreadable = 0
        var seenLinks = Set<FileIdentity>()
        _ = walk(root: path, cancel: cancel) { entry in
            switch entry.event {
            case .file:
                guard let snap = entry.snapshot else { return .proceed }
                if snap.linkCount > 1, !seenLinks.insert(snap.identity).inserted { return .proceed }
                logical += snap.logicalSize
                allocated += snap.allocatedSize
                files += 1
                if newest.map({ snap.modified > $0 }) ?? true { newest = snap.modified }
            case .unreadableDirectory, .error:
                unreadable += 1
            default:
                break
            }
            return .proceed
        }
        return (logical, allocated, files, newest, unreadable)
    }
}
