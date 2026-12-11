import ContentExtraction
import Domain
import FileAccess
import Foundation

// MARK: - Labels and gaps

/// What a person decided about a labeled pair.
public enum ExpectedSimilarity: String, Sendable, Codable, CaseIterable, Hashable {
    case likelyCopy, editedVersion, related, different

    /// The finder relationship that would agree with this label; nil for `different`.
    public var relationship: SimilarityRelationship? {
        switch self {
        case .likelyCopy: .likelyCopy
        case .editedVersion: .editedVersion
        case .related: .related
        case .different: nil
        }
    }
}

/// What the finder reported for a pair it could analyze. `noFinding` (raw value "none") means
/// the finder reported nothing; it is not named `none` so it never reads as `Optional.none`.
public enum PredictedSimilarity: String, Sendable, Codable, CaseIterable, Hashable {
    case likelyCopy, editedVersion, related
    case noFinding = "none"

    public init(_ relationship: SimilarityRelationship?) {
        switch relationship {
        case .likelyCopy: self = .likelyCopy
        case .editedVersion: self = .editedVersion
        case .related: self = .related
        case nil: self = .noFinding
        }
    }

    /// Shown in the app as a copy or an edit (something a person might remove).
    public var isActionable: Bool { self == .likelyCopy || self == .editedVersion }
}

/// Why a labeled pair could not be measured. Such pairs are counted and reported, never
/// silently dropped and never scored as a hit or a miss.
public enum SimilarityGap: String, Sendable, Codable, CaseIterable, Hashable, Error {
    case fileNotFound, fileUnreadable, notRegularFile, sameFile
    case unsupportedType, mixedMedia, mediaHintMismatch
    case cloudPlaceholder, outsideSizeLimits, beyondScanLimit, exactDuplicate
    case imageUnreadable, imageTooSmall
    case textUnavailable, noTextLayer, tooLittleText
    case videoUnreadable, videoTooShort, framesUnavailable

    public var explanation: String {
        switch self {
        case .fileNotFound: "File not found"
        case .fileUnreadable: "File could not be read"
        case .notRegularFile: "Not a regular file (folder, symlink or special file)"
        case .sameFile: "Both entries are the same file or hard links to it"
        case .unsupportedType: "File type the similar-file finder does not analyze"
        case .mixedMedia: "The two files are different media kinds"
        case .mediaHintMismatch: "The manifest media hint does not match the file type"
        case .cloudPlaceholder: "Cloud placeholder whose contents are not on this Mac"
        case .outsideSizeLimits: "File size outside the range the finder considers"
        case .beyondScanLimit: "Beyond the number of files one scan compares"
        case .exactDuplicate: "Byte-identical: handled as a verified exact duplicate, not a similarity"
        case .imageUnreadable: "Picture could not be decoded"
        case .imageTooSmall: "Picture smaller than the minimum dimensions"
        case .textUnavailable: "No readable text (locked, binary or unsupported encoding)"
        case .noTextLayer: "PDF without a text layer (scanned pages are not read)"
        case .tooLittleText: "Too little text to compare"
        case .videoUnreadable: "Video or its picture track could not be read"
        case .videoTooShort: "Video shorter than the minimum duration"
        case .framesUnavailable: "Sample frames could not be decoded"
        }
    }
}

// MARK: - Manifest

/// A held-out set of labeled file pairs. JSON is either a list of pairs or
/// `{ "name": "...", "pairs": [ ... ] }`. Relative paths resolve against the manifest's folder.
public struct SimilarityManifest: Sendable, Codable, Hashable {
    public struct Pair: Sendable, Codable, Hashable {
        public var a: String
        public var b: String
        public var label: ExpectedSimilarity
        /// Original content family, so evaluation sets can be split without leakage.
        public var family: String?
        /// Optional check that both files are this media kind.
        public var media: MediaKind?

        public init(a: String, b: String, label: ExpectedSimilarity, family: String? = nil, media: MediaKind? = nil) {
            self.a = a
            self.b = b
            self.label = label
            self.family = family
            self.media = media
        }

        enum CodingKeys: String, CodingKey { case a, b, label, family, media }

        public init(from decoder: any Decoder) throws {
            try rejectUnknownKeys(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            a = try c.decode(String.self, forKey: .a)
            b = try c.decode(String.self, forKey: .b)
            let rawLabel = try c.decode(String.self, forKey: .label)
            guard let label = ExpectedSimilarity(rawValue: rawLabel) else {
                throw DecodingError.dataCorruptedError(forKey: .label, in: c, debugDescription:
                    "label \"\(rawLabel)\" must be one of \(ExpectedSimilarity.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            self.label = label
            family = try c.decodeIfPresent(String.self, forKey: .family)
            if let rawMedia = try c.decodeIfPresent(String.self, forKey: .media) {
                guard let media = MediaKind(rawValue: rawMedia) else {
                    throw DecodingError.dataCorruptedError(forKey: .media, in: c, debugDescription:
                        "media \"\(rawMedia)\" must be one of \(MediaKind.allCases.map(\.rawValue).joined(separator: ", "))")
                }
                self.media = media
            } else {
                media = nil
            }
        }
    }

    public var name: String?
    public var pairs: [Pair]

    public init(name: String? = nil, pairs: [Pair]) {
        self.name = name
        self.pairs = pairs
    }

    enum CodingKeys: String, CodingKey { case name, pairs }

    public init(from decoder: any Decoder) throws {
        if var list = try? decoder.unkeyedContainer() {
            var pairs: [Pair] = []
            while !list.isAtEnd { pairs.append(try list.decode(Pair.self)) }
            self.init(pairs: pairs)
            return
        }
        try rejectUnknownKeys(CodingKeys.self, in: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decodeIfPresent(String.self, forKey: .name), pairs: try c.decode([Pair].self, forKey: .pairs))
    }

    /// Absolute, dot-free path for a manifest entry. Symlinks are not resolved: like the scanner,
    /// the finder does not follow them.
    public static func resolve(_ path: String, baseDirectory: String?) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        let absolute = expanded.hasPrefix("/") ? expanded : (baseDirectory ?? FileManager.default.currentDirectoryPath) + "/" + expanded
        return URL(fileURLWithPath: absolute).standardized.path
    }

    /// Errors that make the labels unusable as ground truth. Evaluation does not run while any remain.
    public func validationIssues(baseDirectory: String?) -> [String] {
        var issues: [String] = []
        if pairs.isEmpty { issues.append("The manifest has no pairs") }
        var firstIndex: [PairKey: Int] = [:]
        for (index, pair) in pairs.enumerated() {
            if pair.a.isEmpty || pair.b.isEmpty {
                issues.append("Pair \(index + 1) has an empty path")
                continue
            }
            let key = PairKey(Self.resolve(pair.a, baseDirectory: baseDirectory), Self.resolve(pair.b, baseDirectory: baseDirectory))
            if let earlier = firstIndex[key] {
                issues.append("Pairs \(earlier + 1) and \(index + 1) label the same two files; keep one label per pair")
            } else {
                firstIndex[key] = index
            }
        }
        return issues
    }

    /// Problems that do not block evaluation but weaken what it shows.
    public func warnings(baseDirectory: String?) -> [String] {
        var warnings: [String] = []
        let unlabeled = pairs.filter { ($0.family ?? "").isEmpty }.count
        if unlabeled > 0 {
            warnings.append("\(unlabeled) of \(pairs.count) pairs have no content family, so leakage between splits cannot be checked")
        }
        var families: [String: Set<String>] = [:]
        for pair in pairs {
            guard let family = pair.family, !family.isEmpty else { continue }
            for path in [pair.a, pair.b] { families[Self.resolve(path, baseDirectory: baseDirectory), default: []].insert(family) }
        }
        let shared = families.filter { $0.value.count > 1 }.keys.sorted()
        if !shared.isEmpty {
            warnings.append("\(shared.count) file\(shared.count == 1 ? " appears" : "s appear") in more than one content family "
                + "(e.g. \(shared[0])); a split by family would leak them")
        }
        return warnings
    }
}

/// Unordered pair of paths.
struct PairKey: Hashable {
    let first: String
    let second: String

    init(_ a: String, _ b: String) {
        (first, second) = a <= b ? (a, b) : (b, a)
    }
}

// MARK: - Evaluation

/// Measures the similar-file finder against a labeled manifest.
///
/// Read-only: it reads the listed files (metadata, text, decoded thumbnails and frames) and never
/// changes, moves or tags them. It never applies thresholds either. A person reads the report,
/// and any change to `SimilarityThresholds.conservativeDefaults` is a reviewed code change.
/// Scores describe this labeled set only; they are not probabilities and not deletion proof.
public enum SimilarityEvaluation {
    /// Runs the real finder over exactly the manifest's files with `thresholds`, the way a scan
    /// would: byte-identical files are excluded as verified duplicates, and the scan's size limits
    /// and per-scan caps apply. Predictions on pairs nobody labeled are listed, not scored.
    public static func evaluate(_ manifest: SimilarityManifest, baseDirectory: String? = nil,
                                thresholds: SimilarityThresholds = .conservativeDefaults) async -> SimilarityEvaluationReport {
        let issues = manifest.validationIssues(baseDirectory: baseDirectory)
            + thresholds.validationIssues.map { "Thresholds \(thresholds.calibrationRevision): \($0)" }
        let warnings = manifest.warnings(baseDirectory: baseDirectory)
        guard issues.isEmpty else {
            return SimilarityEvaluationReport(manifest: manifest, thresholds: thresholds, issues: issues, warnings: warnings,
                                              outcomes: [], unlabeled: [])
        }

        let resolved = manifest.pairs.map {
            (SimilarityManifest.resolve($0.a, baseDirectory: baseDirectory), SimilarityManifest.resolve($0.b, baseDirectory: baseDirectory))
        }
        var seenPaths = Set<String>()
        let orderedPaths = resolved.flatMap { [$0.0, $0.1] }.filter { seenPaths.insert($0).inserted }

        // 1. What the finder can know about each file on its own. Blocking reads run on a
        //    dedicated queue, as in a scan; video metadata is loaded asynchronously.
        let probeFinder = NearDuplicateFinder(exactGroups: [], thresholds: thresholds)
        var probes = await BlockingWork.run(on: workQueue) {
            Dictionary(uniqueKeysWithValues: orderedPaths.map { ($0, probe($0, finder: probeFinder)) })
        }
        for path in orderedPaths {
            guard let probe = probes[path], probe.kind == .video, probe.analysisGap == nil, let record = probe.record else { continue }
            probes[path]?.analysisGap = await videoGap(record, finder: probeFinder)
        }

        // 2. Mirror the scan: verified-identical files are not similarity findings.
        var comparable: [MediaKind: [FileRecord]] = [:]
        for path in orderedPaths {
            guard let probe = probes[path], let record = probe.record, let kind = probe.kind, probe.analysisGap == nil else { continue }
            comparable[kind, default: []].append(record)
        }
        let candidates = comparable
        let exactGroups = await BlockingWork.run(on: workQueue) { candidates.values.flatMap { exactDuplicateGroups($0) } }
        var exactGroupOf: [String: String] = [:]
        for group in exactGroups { for copy in group.copies { exactGroupOf[copy.path] = group.id } }

        // 3. The real finder, selected and run exactly as a scan runs it.
        let finder = NearDuplicateFinder(exactGroups: exactGroups, thresholds: thresholds)
        let control = WorkControl(cancel: CancellationFlag(), gate: PauseGate()) {}
        let images = NearDuplicateFinder.images(in: comparable[.image] ?? [], thresholds: thresholds)
        let documents = NearDuplicateFinder.documents(in: comparable[.document] ?? [], thresholds: thresholds)
        let videos = NearDuplicateFinder.videos(in: comparable[.video] ?? [], thresholds: thresholds)
        let selected = Set((images + documents + videos).map(\.path))
        var found = await BlockingWork.run(on: workQueue) {
            finder.imagePairs(images, control: control) + finder.documentPairs(documents, control: control)
        }
        found += await finder.videoPairs(videos, control: control)
        var predictions: [PairKey: NearDuplicatePair] = [:]
        for pair in found { predictions[PairKey(pair.a.path, pair.b.path)] = pair }

        // 4. Score each labeled pair, or say why it could not be measured.
        var outcomes: [PairOutcome] = []
        for (index, pair) in manifest.pairs.enumerated() {
            let (pathA, pathB) = resolved[index]
            let probeA = probes[pathA] ?? FileProbe(accessGap: .fileUnreadable)
            let probeB = probes[pathB] ?? FileProbe(accessGap: .fileUnreadable)
            var gap = pairGap(pair, probeA, probeB)
            if gap == nil, !selected.contains(pathA) || !selected.contains(pathB) { gap = .beyondScanLimit }
            if gap == nil, let group = exactGroupOf[pathA], group == exactGroupOf[pathB] { gap = .exactDuplicate }
            let prediction = gap == nil ? predictions[PairKey(pathA, pathB)] : nil
            outcomes.append(PairOutcome(
                index: index + 1, a: pathA, b: pathB, family: pair.family, expected: pair.label,
                media: probeA.kind != nil && probeA.kind == probeB.kind ? probeA.kind : nil,
                predicted: gap == nil ? PredictedSimilarity(prediction?.relationship) : nil,
                gap: gap, analysisRevision: prediction?.analysisRevision
            ))
        }
        let labeled = Set(resolved.map { PairKey($0.0, $0.1) })
        let unlabeled = found.filter { !labeled.contains(PairKey($0.a.path, $0.b.path)) }
            .map { UnlabeledPrediction(a: $0.a.path, b: $0.b.path, media: $0.media, relationship: $0.relationship,
                                       analysisRevision: $0.analysisRevision) }
            .sorted { ($0.a, $0.b) < ($1.a, $1.b) }
        return SimilarityEvaluationReport(manifest: manifest, thresholds: thresholds, issues: [], warnings: warnings,
                                          outcomes: outcomes, unlabeled: unlabeled)
    }

    /// Evaluates each candidate on the same manifest so a person can compare them. The shipped
    /// defaults are evaluated first as the baseline unless `includeBaseline` is false.
    /// Nothing is applied: the finder keeps `SimilarityThresholds.conservativeDefaults`.
    public static func sweep(_ manifest: SimilarityManifest, baseDirectory: String? = nil, candidates: [SimilarityThresholds],
                             includeBaseline: Bool = true) async -> SimilaritySweepReport {
        var list = candidates
        if includeBaseline, !list.contains(.conservativeDefaults) { list.insert(.conservativeDefaults, at: 0) }
        var issues: [String] = []
        if list.isEmpty { issues.append("The sweep has no candidates") }
        var seen = Set<String>()
        for candidate in list where !seen.insert(candidate.calibrationRevision).inserted {
            issues.append("More than one candidate is named \"\(candidate.calibrationRevision)\"; each needs its own calibrationRevision")
        }
        guard issues.isEmpty else { return SimilaritySweepReport(issues: issues, reports: []) }
        var reports: [SimilarityEvaluationReport] = []
        for candidate in list {
            reports.append(await evaluate(manifest, baseDirectory: baseDirectory, thresholds: candidate))
        }
        return SimilaritySweepReport(issues: [], reports: reports)
    }

    /// Metrics over scored outcomes. `media` nil covers every pair, including pairs whose media
    /// kind could not be determined.
    public static func summarize(_ outcomes: [PairOutcome], media: MediaKind?, unlabeledPredictions: Int) -> SimilarityEvaluationSummary {
        let scoped = media.map { kind in outcomes.filter { $0.media == kind } } ?? outcomes
        let scored = scoped.filter { $0.predicted != nil }

        let rows = ExpectedSimilarity.allCases.map { expected in
            let predicted = scored.filter { $0.expected == expected }.compactMap(\.predicted)
            return ConfusionMatrix.Row(expected: expected, counts: PredictedSimilarity.allCases.map { p in predicted.filter { $0 == p }.count })
        }
        let relationships = [SimilarityRelationship.likelyCopy, .editedVersion, .related].map { relationship in
            let target = PredictedSimilarity(relationship)
            let truePositives = scored.filter { $0.expected.relationship == relationship && $0.predicted == target }.count
            let falsePositives = scored.filter { $0.expected.relationship != relationship && $0.predicted == target }.count
            let falseNegatives = scored.filter { $0.expected.relationship == relationship && $0.predicted != target }.count
            return RelationshipMetrics(relationship: relationship, truePositives: truePositives, falsePositives: falsePositives,
                                       falseNegatives: falseNegatives)
        }
        let notDuplicates = scored.filter { $0.expected == .related || $0.expected == .different }
        var gapCounts: [SimilarityGap: Int] = [:]
        for outcome in scoped { if let gap = outcome.gap { gapCounts[gap, default: 0] += 1 } }

        return SimilarityEvaluationSummary(
            media: media,
            labeledPairs: scoped.count,
            analyzablePairs: scored.count,
            notAnalyzable: gapCounts.map { GapCount(gap: $0.key, count: $0.value) }
                .sorted { ($1.count, $0.gap.rawValue) < ($0.count, $1.gap.rawValue) },
            confusion: ConfusionMatrix(rows: rows),
            relationships: relationships,
            notDuplicatesShownAsCopyOrEdit: EvaluationRate(notDuplicates.filter { $0.predicted?.isActionable == true }.count,
                                                           of: notDuplicates.count),
            unlabeledPredictions: unlabeledPredictions
        )
    }

    // MARK: Internals

    static let workQueue = DispatchQueue(label: "ClearSpace.SimilarityEvaluation", qos: .utility)

    struct FileProbe: Sendable {
        var record: FileRecord?
        var kind: MediaKind?
        /// Missing, unreadable or not a regular file: nothing else is known.
        var accessGap: SimilarityGap?
        /// A readable file the finder cannot compare.
        var analysisGap: SimilarityGap?
    }

    /// Blocking checks for one file. Videos get their asynchronous checks in `videoGap`.
    static func probe(_ path: String, finder: NearDuplicateFinder) -> FileProbe {
        let snapshot: FileSnapshot
        switch FileStat.snapshot(atPath: path) {
        case let .success(value): snapshot = value
        case .failure(.notFound): return FileProbe(accessGap: .fileNotFound)
        case .failure: return FileProbe(accessGap: .fileUnreadable)
        }
        guard snapshot.kind == .file else { return FileProbe(accessGap: .notRegularFile) }
        // Sync roots are unknown here; dataless placeholders are still refused.
        let record = FileRecord(path: path, snapshot: snapshot, rootPath: (path as NSString).deletingLastPathComponent,
                                volumeName: "Evaluation", isCloudBacked: false)
        guard let kind = NearDuplicateFinder.mediaKind(ofExtension: record.fileExtension) else {
            return FileProbe(record: record, analysisGap: .unsupportedType)
        }
        var result = FileProbe(record: record, kind: kind)
        if !NearDuplicateFinder.eligible(record) {
            result.analysisGap = .cloudPlaceholder
        } else if !NearDuplicateFinder.withinSizeLimits(record, kind, finder.thresholds) {
            result.analysisGap = .outsideSizeLimits
        } else {
            switch kind {
            case .image:
                if case let .failure(gap) = finder.imageSignature(record) { result.analysisGap = gap }
            case .document:
                if case let .failure(gap) = finder.documentSignature(record, hasher: MinHasher()) { result.analysisGap = gap }
            case .video:
                break
            }
        }
        return result
    }

    static func videoGap(_ record: FileRecord, finder: NearDuplicateFinder) async -> SimilarityGap? {
        switch await finder.videoFacts(record) {
        case let .failure(gap):
            return gap
        case let .success(facts):
            // The finder decodes frames only for candidates; a file whose frames never decode
            // can never be found, so it is reported rather than scored as a miss.
            let frames = await VideoAnalyzer.frameHashes(path: record.path, duration: facts.duration)
            return frames?.count == 3 ? nil : .framesUnavailable
        }
    }

    /// The first reason, in a fixed order, that a pair cannot be measured.
    static func pairGap(_ pair: SimilarityManifest.Pair, _ a: FileProbe, _ b: FileProbe) -> SimilarityGap? {
        if let gap = a.accessGap ?? b.accessGap { return gap }
        guard let ra = a.record, let rb = b.record else { return .fileUnreadable }
        if ra.path == rb.path || ra.snapshot.identity == rb.snapshot.identity { return .sameFile }
        guard let kindA = a.kind, let kindB = b.kind else { return .unsupportedType }
        if kindA != kindB { return .mixedMedia }
        if let hint = pair.media, hint != kindA { return .mediaHintMismatch }
        return a.analysisGap ?? b.analysisGap
    }

    /// Byte-identical groups among same-size files (hard links count once), compared in full.
    static func exactDuplicateGroups(_ files: [FileRecord]) -> [DuplicateGroup] {
        var bySize: [Int64: [FileRecord]] = [:]
        for file in files { bySize[file.size, default: []].append(file) }
        var groups: [DuplicateGroup] = []
        let cancel = CancellationFlag()
        for (size, sameSize) in bySize where sameSize.count > 1 {
            var remaining = sameSize
            while let first = remaining.first {
                remaining.removeFirst()
                var copies = [first]
                remaining.removeAll { other in
                    guard other.snapshot.identity != first.snapshot.identity,
                          (try? ContentReader.contentsEqual(first.path, other.path, expectedA: first.snapshot,
                                                            expectedB: other.snapshot, cancel: cancel)) == true else { return false }
                    copies.append(other)
                    return true
                }
                guard copies.count > 1 else { continue }
                groups.append(DuplicateGroup(id: "evaluation-exact-\(groups.count + 1)", contentHash: "", eachSize: size, copies: copies,
                                             suggestedKeeper: first.path, warnings: [], verifiedAt: Date()))
            }
        }
        return groups
    }
}
