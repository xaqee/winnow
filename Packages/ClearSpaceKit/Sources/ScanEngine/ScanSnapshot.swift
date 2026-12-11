import Domain
import FileAccess
import Foundation

/// What a scan was asked to read, kept so a later refresh reads the same places.
public struct ScanSettings: Sendable, Codable, Hashable {
    public let locations: [ScanLocation]
    public let includeAppCaches: Bool
    public let contentAnalysis: Bool
    public let downloadsPath: String

    public init(locations: [ScanLocation], includeAppCaches: Bool, contentAnalysis: Bool, downloadsPath: String) {
        self.locations = locations
        self.includeAppCaches = includeAppCaches
        self.contentAnalysis = contentAnalysis
        self.downloadsPath = downloadsPath
    }

    public init(_ request: ScanRequest) {
        self.init(locations: request.locations, includeAppCaches: request.includeAppCaches, contentAnalysis: request.contentAnalysis,
                  downloadsPath: request.downloadsPath)
    }
}

/// Where file-change history resumes after a relaunch.
public struct ChangeCursor: Sendable, Codable, Hashable {
    /// FSEvents event ID taken when the scan started, so changes made during the scan are not missed.
    public let eventID: UInt64
    /// FSEvents volume UUID per scanned root. A different UUID means the history cannot be trusted.
    public let volumes: [String: String]

    public init(eventID: UInt64, volumes: [String: String]) {
        self.eventID = eventID
        self.volumes = volumes
    }
}

/// A finished scan saved between launches. It is a rebuildable cache, never evidence for a
/// cleanup: everything taken from it is checked against the disk again before it moves.
public struct ScanSnapshot: Sendable {
    public static let formatVersion = 1

    public var settings: ScanSettings
    public var core: CoreScanResult
    public var content: ContentAnalysisResult?
    public var cursor: ChangeCursor?
    public var changes: ScanChangeSummary?

    public init(settings: ScanSettings, core: CoreScanResult, content: ContentAnalysisResult? = nil, cursor: ChangeCursor? = nil,
                changes: ScanChangeSummary? = nil) {
        self.settings = settings
        self.core = core
        self.content = content
        self.cursor = cursor
        self.changes = changes
    }

    public enum ArchiveError: Error, Sendable { case unsupportedVersion(Int), corrupt }

    // MARK: Archive

    /// Compressed JSON. File records are stored once, inside their location; findings refer to them by path.
    public func archived() throws -> Data {
        let archive = Archive(
            version: Self.formatVersion, settings: settings, cursor: cursor, changes: changes, finishedAt: core.finishedAt,
            wasStopped: core.wasStopped, volume: core.volume, contentAnalysisPending: core.contentAnalysisPending, roots: core.roots,
            duplicates: core.duplicates.map(StoredGroup.init), cacheFindings: core.cacheFindings, largeFiles: core.largeFiles.map(\.path),
            downloads: core.downloads.map(\.path), categories: core.categories.map(StoredPrediction.init),
            content: content.map(StoredContent.init), duplicateFolders: core.duplicateFolders
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let json = try encoder.encode(archive)
        return try (json as NSData).compressed(using: .lzfse) as Data
    }

    public static func unarchive(_ data: Data) throws -> ScanSnapshot {
        let json = try (data as NSData).decompressed(using: .lzfse) as Data
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let archive = try decoder.decode(Archive.self, from: json)
        guard archive.version == formatVersion else { throw ArchiveError.unsupportedVersion(archive.version) }

        let files = archive.roots.flatMap(\.files)
        let byPath = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let core = CoreScanResult(
            roots: archive.roots, files: files, duplicates: archive.duplicates.compactMap { $0.group(byPath) },
            cacheFindings: archive.cacheFindings, largeFiles: archive.largeFiles.compactMap { byPath[$0] },
            downloads: archive.downloads.compactMap { byPath[$0] }, categories: archive.categories.compactMap { $0.prediction(byPath) },
            wasStopped: archive.wasStopped, finishedAt: archive.finishedAt, volume: archive.volume,
            contentAnalysisPending: archive.contentAnalysisPending && archive.content == nil,
            duplicateFolders: archive.duplicateFolders ?? []
        )
        return ScanSnapshot(settings: archive.settings, core: core, content: archive.content.map { $0.result(byPath) },
                            cursor: archive.cursor, changes: archive.changes)
    }

    // MARK: Revalidation

    /// Checks every saved file against the disk. Files that changed or are gone leave every list,
    /// and their locations are returned so they can be scanned again. Cache findings are dropped
    /// here because their contents change constantly; the caller measures them again.
    public func revalidated(cancel: CancellationFlag = CancellationFlag()) -> (snapshot: ScanSnapshot, changedRoots: Set<String>) {
        var changedRoots = Set<String>()
        var valid = Set<String>()
        var roots: [RootScanResult] = []
        for root in core.roots {
            var kept: [FileRecord] = []
            kept.reserveCapacity(root.files.count)
            for file in root.files {
                if cancel.isCancelled { break }
                if case let .success(now) = FileStat.snapshot(atPath: file.path), file.snapshot.stillDescribes(now) {
                    kept.append(file)
                    valid.insert(file.path)
                } else {
                    changedRoots.insert(file.rootPath)
                }
            }
            if !FileStat.exists(root.tree.path ?? "") { changedRoots.insert(root.tree.path ?? root.coverage.location.path) }
            roots.append(RootScanResult(coverage: root.coverage, tree: root.tree, files: kept))
        }
        let files = roots.flatMap(\.files)
        let duplicates = core.duplicates.compactMap { group -> DuplicateGroup? in
            let copies = group.copies.filter { valid.contains($0.path) }
            guard copies.count > 1 else { return nil }
            let keeper = copies.contains { $0.path == group.suggestedKeeper } ? group.suggestedKeeper : copies[0].path
            return DuplicateGroup(id: group.id, contentHash: group.contentHash, eachSize: group.eachSize, copies: copies,
                                  suggestedKeeper: keeper, warnings: group.warnings, verifiedAt: group.verifiedAt)
        }
        let newCore = CoreScanResult(
            roots: roots, files: files, duplicates: duplicates, cacheFindings: [],
            largeFiles: core.largeFiles.filter { valid.contains($0.path) }, downloads: core.downloads.filter { valid.contains($0.path) },
            categories: core.categories.filter { valid.contains($0.file.path) }, wasStopped: core.wasStopped,
            finishedAt: core.finishedAt, volume: VolumeReader.bootVolume(), contentAnalysisPending: false,
            duplicateFolders: core.duplicateFolders.filter { Self.folderPairUnchanged($0) }
        )
        let newContent = content.map { content in
            ContentAnalysisResult(
                categories: content.categories.filter { valid.contains($0.file.path) },
                nearDuplicates: content.nearDuplicates.filter { valid.contains($0.a.path) && valid.contains($0.b.path) },
                analyzedFiles: content.analyzedFiles, wasStopped: content.wasStopped, limits: content.limits
            )
        }
        return (ScanSnapshot(settings: settings, core: newCore, content: newContent, cursor: cursor, changes: changes), changedRoots)
    }
}

extension ScanSnapshot {
    /// Cheap check that both folders still hold the same files at the same sizes. The bytes are
    /// compared again before anything moves.
    static func folderPairUnchanged(_ pair: DuplicateFolderPair) -> Bool {
        guard pair.verifiedAt.timeIntervalSinceNow > -90 * 86_400 else { return false }
        return pair.files.allSatisfy { relative in
            guard case let .success(a) = FileStat.snapshot(atPath: pair.a + "/" + relative),
                  case let .success(b) = FileStat.snapshot(atPath: pair.b + "/" + relative) else { return false }
            return a.kind == .file && b.kind == .file && a.logicalSize == b.logicalSize && a.modified <= pair.verifiedAt && b.modified <= pair.verifiedAt
        }
    }
}

// MARK: - Stored forms

private struct Archive: Codable {
    let version: Int
    let settings: ScanSettings
    let cursor: ChangeCursor?
    let changes: ScanChangeSummary?
    let finishedAt: Date
    let wasStopped: Bool
    let volume: VolumeInfo
    let contentAnalysisPending: Bool
    let roots: [RootScanResult]
    let duplicates: [StoredGroup]
    let cacheFindings: [CacheFinding]
    let largeFiles: [String]
    let downloads: [String]
    let categories: [StoredPrediction]
    let content: StoredContent?
    let duplicateFolders: [DuplicateFolderPair]?
}

private struct StoredGroup: Codable {
    let id: String
    let hash: String
    let size: Int64
    let copies: [String]
    let keeper: String
    let warnings: [DuplicateWarning]
    let verifiedAt: Date

    init(_ group: DuplicateGroup) {
        id = group.id
        hash = group.contentHash
        size = group.eachSize
        copies = group.copies.map(\.path)
        keeper = group.suggestedKeeper
        warnings = group.warnings
        verifiedAt = group.verifiedAt
    }

    func group(_ files: [String: FileRecord]) -> DuplicateGroup? {
        let records = copies.compactMap { files[$0] }
        guard records.count > 1 else { return nil }
        return DuplicateGroup(id: id, contentHash: hash, eachSize: size, copies: records,
                              suggestedKeeper: records.contains { $0.path == keeper } ? keeper : records[0].path,
                              warnings: warnings, verifiedAt: verifiedAt)
    }
}

private struct StoredPrediction: Codable {
    let p: String
    let c: CategoryID
    let b: ScoreBand
    let e: String
    let k: EvidenceKind
    let r: String
    let v: String?

    init(_ prediction: CategoryPrediction) {
        p = prediction.file.path
        c = prediction.category
        b = prediction.band
        e = prediction.evidence
        k = prediction.evidenceKind
        r = prediction.modelRevision
        v = prediction.coverage
    }

    func prediction(_ files: [String: FileRecord]) -> CategoryPrediction? {
        files[p].map { CategoryPrediction(file: $0, category: c, band: b, evidence: e, evidenceKind: k, modelRevision: r, coverage: v) }
    }
}

private struct StoredPair: Codable {
    let id: String
    let media: MediaKind
    let relationship: SimilarityRelationship
    let a: String
    let b: String
    let aFacts: String
    let bFacts: String
    let coverage: String
    let limitation: String
    let evidence: [String]
    let differences: [FactDifference]
    let revision: String

    init(_ pair: NearDuplicatePair) {
        id = pair.id
        media = pair.media
        relationship = pair.relationship
        a = pair.a.path
        b = pair.b.path
        aFacts = pair.aFacts
        bFacts = pair.bFacts
        coverage = pair.coverage
        limitation = pair.limitation
        evidence = pair.evidence
        differences = pair.differences
        revision = pair.analysisRevision
    }

    func pair(_ files: [String: FileRecord]) -> NearDuplicatePair? {
        guard let fa = files[a], let fb = files[b] else { return nil }
        return NearDuplicatePair(id: id, media: media, relationship: relationship, a: fa, b: fb, aFacts: aFacts, bFacts: bFacts,
                                 coverage: coverage, limitation: limitation, evidence: evidence, differences: differences,
                                 analysisRevision: revision)
    }
}

private struct StoredContent: Codable {
    let categories: [StoredPrediction]
    let pairs: [StoredPair]
    let analyzedFiles: Int
    let wasStopped: Bool
    let limits: [String]

    init(_ result: ContentAnalysisResult) {
        categories = result.categories.map(StoredPrediction.init)
        pairs = result.nearDuplicates.map(StoredPair.init)
        analyzedFiles = result.analyzedFiles
        wasStopped = result.wasStopped
        limits = result.limits
    }

    func result(_ files: [String: FileRecord]) -> ContentAnalysisResult {
        ContentAnalysisResult(categories: categories.compactMap { $0.prediction(files) }, nearDuplicates: pairs.compactMap { $0.pair(files) },
                              analyzedFiles: analyzedFiles, wasStopped: wasStopped, limits: limits)
    }
}
