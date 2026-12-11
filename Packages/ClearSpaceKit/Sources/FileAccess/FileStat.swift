import Darwin
import Domain
import Foundation

public enum FileAccessError: Error, Sendable, Equatable {
    case notFound
    case permissionDenied
    case changed
    case symlinkInPath
    case outsideScope
    case notRegularFile
    case cancelled
    case posix(Int32)

    init(errno code: Int32) {
        switch code {
        case ENOENT, ENOTDIR: self = .notFound
        case EPERM, EACCES: self = .permissionDenied
        default: self = .posix(code)
        }
    }
}

public enum FileStat {
    /// `lstat` without following a final symlink.
    public static func snapshot(atPath path: String) -> Result<FileSnapshot, FileAccessError> {
        var st = stat()
        guard lstat(path, &st) == 0 else { return .failure(FileAccessError(errno: errno)) }
        return .success(snapshot(from: st))
    }

    public static func snapshot(from st: stat) -> FileSnapshot {
        let kind: EntryKind = switch st.st_mode & S_IFMT {
        case S_IFREG: .file
        case S_IFDIR: .directory
        case S_IFLNK: .symlink
        default: .other
        }
        return FileSnapshot(
            identity: FileIdentity(device: Int64(st.st_dev), inode: st.st_ino),
            kind: kind,
            logicalSize: Int64(st.st_size),
            allocatedSize: Int64(st.st_blocks) * 512,
            modified: date(st.st_mtimespec),
            created: date(st.st_birthtimespec),
            linkCount: Int(st.st_nlink),
            flags: st.st_flags
        )
    }

    static func date(_ ts: timespec) -> Date {
        Date(timeIntervalSince1970: TimeInterval(ts.tv_sec) + TimeInterval(ts.tv_nsec) / 1_000_000_000)
    }

    /// Canonical absolute path with symlinks resolved, or nil if it does not exist.
    public static func canonicalPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    public static func exists(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
    }

    /// Verifies that `path` is inside `root` and that no ancestor between them is a
    /// symlink or a non-directory. `root` must already be canonical.
    public static func validateAncestry(of path: String, within root: String) -> FileAccessError? {
        guard PathPolicy.isWithin(path, root), path != root else { return .outsideScope }
        var st = stat()
        guard lstat(root, &st) == 0 else { return FileAccessError(errno: errno) }
        guard st.st_mode & S_IFMT == S_IFDIR else { return .symlinkInPath }
        let relative = path.dropFirst(root == "/" ? 1 : root.count + 1)
        var current = root == "/" ? "" : root
        let components = relative.split(separator: "/", omittingEmptySubsequences: true)
        for component in components.dropLast() {
            if component == ".." || component == "." { return .outsideScope }
            current += "/" + component
            guard lstat(current, &st) == 0 else { return FileAccessError(errno: errno) }
            guard st.st_mode & S_IFMT == S_IFDIR else { return .symlinkInPath }
        }
        if let last = components.last, last == ".." || last == "." { return .outsideScope }
        return nil
    }
}
