import CryptoKit
import Domain
import FileAccess
import Foundation

/// Finds whole folders that are copies of each other, starting from verified duplicate files.
/// A pair is reported only when both folders hold exactly the same names in the same places,
/// nothing but regular files (no links), and every file was compared byte for byte.
public struct DuplicateFolderFinder: Sendable {
    public let maxFiles: Int
    public let maxBytes: Int64

    public init(maxFiles: Int = 5_000, maxBytes: Int64 = 20_000_000_000) {
        self.maxFiles = maxFiles
        self.maxBytes = maxBytes
    }

    public func find(groups: [DuplicateGroup], cancel: CancellationFlag) -> [DuplicateFolderPair] {
        // Candidate folder pairs: walk up from two copies while the names on the way match.
        var support: [Pair: Int] = [:]
        var roots: [String: String] = [:]
        for group in groups {
            for (i, x) in group.copies.enumerated() {
                for y in group.copies[(i + 1)...] where x.name == y.name {
                    var a = (x.path as NSString).deletingLastPathComponent
                    var b = (y.path as NSString).deletingLastPathComponent
                    roots[a] = x.rootPath
                    roots[b] = y.rootPath
                    // Scanned locations themselves are never offered as a copy.
                    while a != b, a != x.rootPath, b != y.rootPath, !PathPolicy.isWithin(a, b), !PathPolicy.isWithin(b, a),
                          PathPolicy.isWithin(a, x.rootPath), PathPolicy.isWithin(b, y.rootPath) {
                        support[Pair(a, b), default: 0] += 1
                        roots[a] = x.rootPath
                        roots[b] = y.rootPath
                        guard PathPolicy.lastComponent(a) == PathPolicy.lastComponent(b) else { break }
                        a = (a as NSString).deletingLastPathComponent
                        b = (b as NSString).deletingLastPathComponent
                    }
                }
            }
        }
        // Largest first, so an outer verified pair hides the identical folders inside it.
        let candidates = support.filter { $0.value >= 2 }.keys.sorted {
            ($0.a.split(separator: "/").count, -(support[$0] ?? 0)) < ($1.a.split(separator: "/").count, -(support[$1] ?? 0))
        }
        var found: [DuplicateFolderPair] = []
        for candidate in candidates {
            if cancel.isCancelled { break }
            if found.contains(where: { covered(candidate, by: $0) }) { continue }
            if let pair = verify(candidate.a, candidate.b, aRoot: roots[candidate.a] ?? candidate.a, bRoot: roots[candidate.b] ?? candidate.b,
                                 cancel: cancel) {
                found.append(pair)
            }
        }
        return found.sorted { $0.totalSize > $1.totalSize }
    }

    func covered(_ candidate: Pair, by pair: DuplicateFolderPair) -> Bool {
        let inside = { (path: String) in PathPolicy.isWithin(path, pair.a) || PathPolicy.isWithin(path, pair.b) }
        return inside(candidate.a) || inside(candidate.b)
    }

    /// Lists both folders and compares every file. Nil when anything differs or cannot be read.
    public func verify(_ a: String, _ b: String, aRoot: String, bRoot: String, cancel: CancellationFlag) -> DuplicateFolderPair? {
        guard let left = listing(a, cancel: cancel), let right = listing(b, cancel: cancel), !left.isEmpty,
              Set(left.keys) == Set(right.keys) else { return nil }
        var total: Int64 = 0
        for (relative, snapshotA) in left {
            guard let snapshotB = right[relative], snapshotA.logicalSize == snapshotB.logicalSize,
                  snapshotA.identity != snapshotB.identity else { return nil }
            total += snapshotA.logicalSize
        }
        for (relative, snapshotA) in left {
            if cancel.isCancelled { return nil }
            let equal = (try? ContentReader.contentsEqual(a + "/" + relative, b + "/" + relative, expectedA: snapshotA,
                                                          expectedB: right[relative]!, cancel: cancel)) ?? false
            guard equal else { return nil }
        }
        let id = SHA256.hash(data: Data("\(a)\u{0}\(b)".utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return DuplicateFolderPair(id: id, a: a, b: b,
                                   aRoot: aRoot, bRoot: bRoot, files: left.keys.sorted(), totalSize: total, verifiedAt: Date())
    }

    /// Relative path → snapshot for every regular file. Nil for links, unreadable entries, other
    /// drives, or folders over the limits.
    func listing(_ folder: String, cancel: CancellationFlag) -> [String: FileSnapshot]? {
        var files: [String: FileSnapshot] = [:]
        var bytes: Int64 = 0
        var device: Int64?
        var usable = true
        let outcome = TreeWalker.walk(root: folder, cancel: cancel) { entry in
            if entry.level == 0 { device = entry.snapshot?.identity.device }
            switch entry.event {
            case .enterDirectory, .leaveDirectory:
                if let snapshot = entry.snapshot, snapshot.identity.device != device { usable = false }
                return usable ? .proceed : .skipChildren
            case .file where entry.name == ".DS_Store":
                return .proceed
            case .file:
                guard let snapshot = entry.snapshot, !snapshot.isDataless else {
                    usable = false
                    return .proceed
                }
                files[String(entry.path.dropFirst(folder.count + 1))] = snapshot
                bytes += snapshot.logicalSize
                if files.count > maxFiles || bytes > maxBytes { usable = false }
                return .proceed
            default:
                usable = false
                return .skipChildren
            }
        }
        return usable && outcome == .completed ? files : nil
    }

    struct Pair: Hashable {
        let a: String
        let b: String

        /// Order-independent, so (A, B) and (B, A) are one candidate.
        init(_ x: String, _ y: String) {
            (a, b) = x < y ? (x, y) : (y, x)
        }
    }
}
