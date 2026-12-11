import Domain
import FileAccess
import Foundation

/// Verified exact duplicates:
/// size partition → hard-link collapse → sampled hash → full SHA-256 → byte comparison.
public struct DuplicateFinder: Sendable {
    public struct Progress: Sendable {
        public let bytesDone: Int64
        public let bytesTotal: Int64
        public let groupsFound: Int
    }

    public let minimumSize: Int64
    /// Folders whose copies are preferred as keepers (e.g. Documents, Pictures).
    public let preferredKeeperFolders: [String]
    /// Folders whose copies are least preferred (e.g. Downloads, Desktop).
    public let discouragedKeeperFolders: [String]

    public init(minimumSize: Int64 = 1024, preferredKeeperFolders: [String] = [], discouragedKeeperFolders: [String] = []) {
        self.minimumSize = minimumSize
        self.preferredKeeperFolders = preferredKeeperFolders
        self.discouragedKeeperFolders = discouragedKeeperFolders
    }

    public func findGroups(in files: [FileRecord], cancel: CancellationFlag, progress: (Progress) -> Void = { _ in }) -> [DuplicateGroup] {
        let eligible = files.filter {
            $0.snapshot.kind == .file && $0.size >= minimumSize && !$0.isCloudBacked && !$0.snapshot.isDataless
        }

        // 1. Partition by logical length and drop singletons.
        var bySize: [Int64: [FileRecord]] = [:]
        for file in eligible { bySize[file.size, default: []].append(file) }

        // 2. Hard links to one inode are one object, not duplicate storage.
        var candidates: [[FileRecord]] = []
        for (_, group) in bySize where group.count > 1 {
            var seen = Set<FileIdentity>()
            let unique = group.filter { seen.insert($0.snapshot.identity).inserted }
            if unique.count > 1 { candidates.append(unique) }
        }

        // 3. Sampled windows filter out most non-matches cheaply.
        var sampled: [[FileRecord]] = []
        for group in candidates {
            if cancel.isCancelled { return [] }
            var bySample: [String: [FileRecord]] = [:]
            for file in group {
                guard let digest = try? ContentReader.sampleDigest(path: file.path, expected: file.snapshot) else { continue }
                bySample[digest, default: []].append(file)
            }
            sampled.append(contentsOf: bySample.values.filter { $0.count > 1 })
        }

        // 4. Full streaming hash.
        let totalBytes = sampled.reduce(Int64(0)) { $0 + $1.reduce(0) { $0 + $1.size } }
        var doneBytes: Int64 = 0
        var groups: [DuplicateGroup] = []
        for group in sampled {
            if cancel.isCancelled { break }
            var byHash: [String: [FileRecord]] = [:]
            for file in group {
                if cancel.isCancelled { break }
                let digest = try? ContentReader.fullDigest(path: file.path, expected: file.snapshot, cancel: cancel) { n in
                    doneBytes += Int64(n)
                }
                if let digest { byHash[digest, default: []].append(file) }
                progress(Progress(bytesDone: doneBytes, bytesTotal: totalBytes, groupsFound: groups.count))
            }
            for (hash, members) in byHash where members.count > 1 {
                if let verified = verify(hash: hash, members: members, cancel: cancel) { groups.append(verified) }
            }
        }
        progress(Progress(bytesDone: totalBytes, bytesTotal: totalBytes, groupsFound: groups.count))
        return groups.sorted { $0.reclaimableSize > $1.reclaimableSize }
    }

    /// Updates groups after some locations were rescanned. Files outside `changedRoots` are unchanged
    /// since `previous` was verified, so their groups are kept; only changed files and unchanged files of
    /// the same length are hashed again. A group that gains copies is byte-compared again in full.
    public func refreshGroups(previous: [DuplicateGroup], files: [FileRecord], changedRoots: Set<String>, cancel: CancellationFlag,
                              progress: (Progress) -> Void = { _ in }) -> [DuplicateGroup] {
        let changed = files.filter { changedRoots.contains($0.rootPath) }
        let changedSizes = Set(changed.map(\.size))
        let candidates = files.filter { changedRoots.contains($0.rootPath) || changedSizes.contains($0.size) }
        let fresh = findGroups(in: candidates, cancel: cancel, progress: progress)
        if cancel.isCancelled { return [] }

        // Unchanged copies keep their earlier verification.
        var kept: [String: DuplicateGroup] = [:]
        for group in previous {
            let copies = group.copies.filter { !changedRoots.contains($0.rootPath) }
            guard copies.count > 1 else { continue }
            kept[group.contentHash] = DuplicateGroup(id: group.id, contentHash: group.contentHash, eachSize: group.eachSize, copies: copies,
                                                     suggestedKeeper: copies.contains { $0.path == group.suggestedKeeper } ? group.suggestedKeeper : copies[0].path,
                                                     warnings: group.warnings, verifiedAt: group.verifiedAt)
        }
        var result: [DuplicateGroup] = []
        for group in fresh {
            guard let old = kept.removeValue(forKey: group.contentHash) else {
                result.append(group)
                continue
            }
            // One entry per object: hard links to one inode are not extra copies.
            var seen = Set<FileIdentity>()
            let union = (old.copies + group.copies).filter { seen.insert($0.snapshot.identity).inserted }
            if let merged = verify(hash: group.contentHash, members: union, cancel: cancel) { result.append(merged) }
        }
        result.append(contentsOf: kept.values)
        return result.sorted { $0.reclaimableSize > $1.reclaimableSize }
    }

    /// 5. Byte-compare each member against a reference copy and attach review warnings.
    func verify(hash: String, members: [FileRecord], cancel: CancellationFlag) -> DuplicateGroup? {
        let reference = members[0]
        var confirmed = [reference]
        for other in members.dropFirst() {
            let equal = (try? ContentReader.contentsEqual(reference.path, other.path, expectedA: reference.snapshot,
                                                          expectedB: other.snapshot, cancel: cancel)) ?? false
            if equal { confirmed.append(other) }
        }
        guard confirmed.count > 1 else { return nil }

        var warnings: [DuplicateWarning] = []
        let metadata = confirmed.map { ExtendedAttributes.userVisibleMetadata($0.path) }
        if Set(metadata).count > 1 { warnings.append(.metadataDiffers) }
        if Set(confirmed.map(\.volumeName)).count > 1 { warnings.append(.spansVolumes) }

        let ordered = confirmed.sorted { keeperScore($0) > keeperScore($1) }
        return DuplicateGroup(
            id: String(hash.prefix(24)),
            contentHash: hash,
            eachSize: reference.size,
            copies: ordered,
            suggestedKeeper: ordered[0].path,
            warnings: warnings,
            verifiedAt: Date()
        )
    }

    /// Suggests a keeper without assuming the newest or shortest name is the original.
    func keeperScore(_ file: FileRecord) -> Double {
        var score = 0.0
        if preferredKeeperFolders.contains(where: { PathPolicy.isWithin(file.path, $0) }) { score += 4 }
        if discouragedKeeperFolders.contains(where: { PathPolicy.isWithin(file.path, $0) }) { score -= 3 }
        let stem = ((file.name as NSString).deletingPathExtension).lowercased()
        if stem.hasSuffix(" copy") || stem.range(of: #"(\(\d+\)| \d+| copy \d+)$"#, options: .regularExpression) != nil {
            score -= 2
        }
        // Older birth time is weak evidence of the original.
        if let created = file.snapshot.created { score += max(0, min(1, -created.timeIntervalSinceNow / (86_400 * 3650))) }
        score -= Double(file.path.split(separator: "/").count) * 0.01
        return score
    }
}
