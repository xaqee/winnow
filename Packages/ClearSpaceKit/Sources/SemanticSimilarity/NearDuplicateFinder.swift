import ContentExtraction
import CoreGraphics
import Domain
import FileAccess
import Foundation

/// Pause, cancel and progress hooks for background analysis.
public struct WorkControl: Sendable {
    public let cancel: CancellationFlag
    public let gate: PauseGate
    public let tick: @Sendable () -> Void

    public init(cancel: CancellationFlag, gate: PauseGate, tick: @escaping @Sendable () -> Void) {
        self.cancel = cancel
        self.gate = gate
        self.tick = tick
    }

    /// Blocking checkpoint for dedicated worker queues.
    public func checkpoint() -> Bool {
        gate.waitIfPaused(cancel: cancel)
        tick()
        return !cancel.isCancelled
    }

    /// Non-blocking checkpoint for async work.
    public func asyncCheckpoint() async -> Bool {
        while gate.isPaused && !cancel.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
        }
        tick()
        return !cancel.isCancelled
    }
}

/// Discovers likely near-duplicates and related files. Every result is review-only:
/// nothing here is preselected, and nothing is reported as identical.
public struct NearDuplicateFinder: Sendable {
    public static let maxImages = 15_000
    public static let maxDocuments = 5_000
    public static let maxVideos = 400
    /// Office and OpenDocument files are compared by their document text; iWork files are not,
    /// because only a preview of their first page can be read.
    static let documentExtensions: Set<String> = ["pdf", "txt", "md", "markdown", "rtf", "docx", "xlsx", "pptx", "odt", "ods", "odp"]

    /// Paths in the same verified-identical group are already handled there.
    let exactGroupOf: [String: String]
    /// Decision limits. The scan always uses `SimilarityThresholds.conservativeDefaults`; only the
    /// evaluation harness passes candidates. Each pair records `thresholds.calibrationRevision`.
    public let thresholds: SimilarityThresholds

    /// `thresholds` must be valid (`validationIssues` empty); the evaluation harness checks
    /// candidates before building a finder.
    public init(exactGroups: [DuplicateGroup], thresholds: SimilarityThresholds = .conservativeDefaults) {
        precondition(thresholds.validationIssues.isEmpty, "Invalid similarity thresholds: \(thresholds.validationIssues)")
        var map: [String: String] = [:]
        for group in exactGroups { for copy in group.copies { map[copy.path] = group.id } }
        exactGroupOf = map
        self.thresholds = thresholds
    }

    public static func eligible(_ file: FileRecord) -> Bool {
        !file.isCloudBacked && !file.snapshot.isDataless && file.snapshot.kind == .file
    }

    public static func images(in files: [FileRecord], thresholds: SimilarityThresholds = .conservativeDefaults) -> [FileRecord] {
        Array(files.filter { eligible($0) && ImageAnalyzer.imageExtensions.contains($0.fileExtension) && withinSizeLimits($0, .image, thresholds) }
            .sorted { $0.size > $1.size }.prefix(maxImages))
    }

    public static func documents(in files: [FileRecord], thresholds: SimilarityThresholds = .conservativeDefaults) -> [FileRecord] {
        Array(files.filter {
            eligible($0) && documentExtensions.contains($0.fileExtension) && withinSizeLimits($0, .document, thresholds)
        }.sorted { $0.size > $1.size }.prefix(maxDocuments))
    }

    public static func videos(in files: [FileRecord], thresholds: SimilarityThresholds = .conservativeDefaults) -> [FileRecord] {
        Array(files.filter { eligible($0) && VideoAnalyzer.videoExtensions.contains($0.fileExtension) && withinSizeLimits($0, .video, thresholds) }
            .sorted { $0.size > $1.size }.prefix(maxVideos))
    }

    /// The media kind the finder would analyze a file extension as, if any.
    static func mediaKind(ofExtension ext: String) -> MediaKind? {
        if ImageAnalyzer.imageExtensions.contains(ext) { return .image }
        if documentExtensions.contains(ext) { return .document }
        if VideoAnalyzer.videoExtensions.contains(ext) { return .video }
        return nil
    }

    static func withinSizeLimits(_ file: FileRecord, _ kind: MediaKind, _ thresholds: SimilarityThresholds) -> Bool {
        switch kind {
        case .image: file.size >= thresholds.image.minimumFileSize
        case .document: file.size >= thresholds.document.minimumFileSize && file.size <= thresholds.document.maximumFileSize
        case .video: file.size >= thresholds.video.minimumFileSize
        }
    }

    /// The `analysisRevision` recorded on pairs of this media kind: the analyzer revision plus
    /// the calibration revision of the thresholds that named the relationship.
    public func analysisRevision(for media: MediaKind) -> String {
        Self.analysisRevision(for: media, thresholds: thresholds)
    }

    static func analysisRevision(for media: MediaKind, thresholds: SimilarityThresholds) -> String {
        switch media {
        case .image: thresholds.stamp(ImageAnalyzer.revision)
        case .document: thresholds.stamp("minhash128-w4+" + TextExtractor.revision)
        case .video: thresholds.stamp(VideoAnalyzer.revision)
        }
    }

    func sameExactGroup(_ a: String, _ b: String) -> Bool {
        guard let ga = exactGroupOf[a] else { return false }
        return ga == exactGroupOf[b]
    }

    static func pairID(_ a: String, _ b: String) -> String {
        let key = a < b ? a + "\u{0}" + b : b + "\u{0}" + a
        return String(format: "%016llx", MinHasher.fnv1a(key))
    }

    // MARK: Images

    struct ImageSignature {
        let file: FileRecord
        let hash: UInt64
        let facts: ImageFacts
    }

    /// Header facts and difference hash, or why the picture cannot be compared.
    func imageSignature(_ file: FileRecord) -> Result<ImageSignature, SimilarityGap> {
        let t = thresholds.image
        guard let facts = ImageAnalyzer.facts(path: file.path) else { return .failure(.imageUnreadable) }
        guard facts.width >= t.minimumPixelDimension, facts.height >= t.minimumPixelDimension else { return .failure(.imageTooSmall) }
        guard let thumb = ImageAnalyzer.thumbnail(path: file.path, maxPixel: 256),
              let hash = ImageAnalyzer.differenceHash(thumb) else { return .failure(.imageUnreadable) }
        return .success(ImageSignature(file: file, hash: hash, facts: facts))
    }

    public func imagePairs(_ images: [FileRecord], control: WorkControl) -> [NearDuplicatePair] {
        let t = thresholds.image
        var signatures: [ImageSignature] = []
        for file in images {
            guard control.checkpoint() else { return [] }
            guard case let .success(signature) = autoreleasepool(invoking: { imageSignature(file) }) else { continue }
            signatures.append(signature)
        }

        // Pigeonhole LSH: two hashes within 7 bits share at least one identical byte.
        var buckets: [Int: [Int]] = [:]
        for (index, sig) in signatures.enumerated() {
            for band in 0..<8 {
                buckets[band << 8 | Int((sig.hash >> (UInt64(band) * 8)) & 0xff), default: []].append(index)
            }
        }
        var best: [Int: [(other: Int, distance: Int)]] = [:]
        var seen = Set<Int>()
        for (_, members) in buckets where members.count > 1 && members.count <= t.maxBucketSize {
            for i in 0..<members.count {
                for j in (i + 1)..<members.count {
                    let a = members[i], b = members[j]
                    let sa = signatures[a], sb = signatures[b]
                    let distance = ImageAnalyzer.hammingDistance(sa.hash, sb.hash)
                    // The cheap distance test runs first, so only close pairs are remembered.
                    guard distance <= t.candidateMaxHashDistance,
                          seen.insert(min(a, b) * signatures.count + max(a, b)).inserted,
                          abs(sa.facts.aspectRatio - sb.facts.aspectRatio) <= t.aspectRatioTolerance * max(sa.facts.aspectRatio, 0.01),
                          !sameExactGroup(sa.file.path, sb.file.path), sa.file.snapshot.identity != sb.file.snapshot.identity
                    else { continue }
                    best[min(a, b), default: []].append((max(a, b), distance))
                }
            }
        }

        var pairs: [NearDuplicatePair] = []
        for (a, candidates) in best {
            for candidate in candidates.sorted(by: { $0.distance < $1.distance }).prefix(t.maxCandidatesPerImage) {
                if control.cancel.isCancelled { return pairs }
                let sa = signatures[a], sb = signatures[candidate.other]
                if let pair = autoreleasepool(invoking: { imagePair(sa, sb, hashDistance: candidate.distance) }) { pairs.append(pair) }
            }
        }
        return pairs
    }

    func imagePair(_ sa: ImageSignature, _ sb: ImageSignature, hashDistance: Int) -> NearDuplicatePair? {
        // Rerank with Vision feature prints. Thresholds are conservative defaults pending a
        // labeled evaluation set (see SimilarityThresholds); they are never shown as a probability.
        let t = thresholds.image
        var featureDistance: Float?
        if let ta = ImageAnalyzer.thumbnail(path: sa.file.path, maxPixel: 384), let tb = ImageAnalyzer.thumbnail(path: sb.file.path, maxPixel: 384) {
            featureDistance = ImageAnalyzer.featureDistance(ta, tb)
        }
        if hashDistance > t.featureCheckAboveHashDistance, let featureDistance, featureDistance > t.maxFeatureDistance { return nil }

        let sameShape = sa.facts.width == sb.facts.width && sa.facts.height == sb.facts.height
        // Same dimensions and format but different bytes means the pixels were changed:
        // treat it as an edit unless the visual features are practically identical.
        let reencoded = !sameShape || sa.facts.typeName != sb.facts.typeName
            || (featureDistance.map { $0 < t.sameFeaturesBelowDistance } ?? false)
        let relationship: SimilarityRelationship = hashDistance <= t.likelyCopyMaxHashDistance && reencoded ? .likelyCopy : .editedVersion
        var evidence = [String(localized: "Picture fingerprints differ in \(hashDistance) of 64 positions")]
        if featureDistance != nil { evidence.append(String(localized: "On-device visual features agree")) }
        if !sameShape { evidence.append(String(localized: "Same aspect ratio at different sizes")) }
        let (first, second) = sa.file.size >= sb.file.size ? (sa, sb) : (sb, sa)
        return NearDuplicatePair(
            id: Self.pairID(first.file.path, second.file.path),
            media: .image,
            relationship: relationship,
            a: first.file, b: second.file,
            aFacts: String(localized: "\(first.facts.dimensions) · \(first.facts.typeName)"),
            bFacts: String(localized: "\(second.facts.dimensions) · \(second.facts.typeName)"),
            coverage: String(localized: "Whole picture compared at reduced size"),
            limitation: relationship == .likelyCopy
                ? String(localized: "These look the same at reduced size. Fine detail, edits and metadata can still differ, so compare before choosing.")
                : String(localized: "Similar pictures can be different shots or edits. Look closely before choosing."),
            evidence: evidence,
            differences: [
                FactDifference(label: "Dimensions", a: first.facts.dimensions, b: second.facts.dimensions),
                FactDifference(label: "Format", a: first.facts.typeName, b: second.facts.typeName),
                FactDifference(label: String(localized: "File size"), a: Self.bytes(first.file.size), b: Self.bytes(second.file.size)),
                FactDifference(label: "Modified", a: Self.date(first.file.snapshot.modified), b: Self.date(second.file.snapshot.modified)),
                FactDifference(label: "Camera", a: first.facts.cameraModel ?? String(localized: "None recorded"), b: second.facts.cameraModel ?? String(localized: "None recorded")),
            ],
            analysisRevision: analysisRevision(for: .image)
        )
    }

    // MARK: Documents

    struct DocumentSignature {
        let file: FileRecord
        let minhash: [UInt64]
        let fields: Set<String>
        let words: Int
        let pages: Int
        let coverage: String
        let complete: Bool
    }

    /// Text signature, or why the document cannot be compared.
    func documentSignature(_ file: FileRecord, hasher: MinHasher) -> Result<DocumentSignature, SimilarityGap> {
        let t = thresholds.document
        guard let text = TextExtractor.extract(path: file.path) else { return .failure(.textUnavailable) }
        guard text.hasTextLayer else { return .failure(.noTextLayer) }
        guard text.text.count >= t.minimumCharacters else { return .failure(.tooLittleText) }
        let words = TextExtractor.words(in: text.text)
        let shingles = MinHasher.shingles(words)
        guard shingles.count >= t.minimumShingles else { return .failure(.tooLittleText) }
        return .success(DocumentSignature(
            file: file, minhash: hasher.signature(of: shingles), fields: TextExtractor.criticalFields(in: text.text),
            words: words.count, pages: text.totalPages, coverage: text.coverageDescription, complete: text.isComplete
        ))
    }

    public func documentPairs(_ documents: [FileRecord], control: WorkControl) -> [NearDuplicatePair] {
        let t = thresholds.document
        let hasher = MinHasher()
        var signatures: [DocumentSignature] = []
        for file in documents {
            guard control.checkpoint() else { return [] }
            guard case let .success(signature) = autoreleasepool(invoking: { documentSignature(file, hasher: hasher) }) else { continue }
            signatures.append(signature)
        }

        var buckets: [UInt64: [Int]] = [:]
        for (index, sig) in signatures.enumerated() {
            for key in hasher.bandKeys(sig.minhash) { buckets[key, default: []].append(index) }
        }
        var seen = Set<Int>()
        var pairs: [NearDuplicatePair] = []
        for (_, members) in buckets where members.count > 1 && members.count <= t.maxBucketSize {
            for i in 0..<members.count {
                for j in (i + 1)..<members.count {
                    let a = members[i], b = members[j]
                    guard seen.insert(min(a, b) * signatures.count + max(a, b)).inserted else { continue }
                    let sa = signatures[a], sb = signatures[b]
                    guard !sameExactGroup(sa.file.path, sb.file.path), sa.file.snapshot.identity != sb.file.snapshot.identity else { continue }
                    let similarity = MinHasher.similarity(sa.minhash, sb.minhash)
                    guard similarity >= t.relatedMinSimilarity else { continue }
                    pairs.append(documentPair(sa, sb, similarity: similarity))
                }
            }
        }
        return pairs
    }

    func documentPair(_ sa: DocumentSignature, _ sb: DocumentSignature, similarity: Double) -> NearDuplicatePair {
        let t = thresholds.document
        let onlyA = sa.fields.subtracting(sb.fields).sorted()
        let onlyB = sb.fields.subtracting(sa.fields).sorted()
        let fieldsDiffer = !onlyA.isEmpty || !onlyB.isEmpty
        let relationship: SimilarityRelationship
        if similarity >= t.likelyCopyMinSimilarity && !fieldsDiffer {
            relationship = .likelyCopy
        } else if similarity >= t.editedVersionMinSimilarity {
            relationship = .editedVersion
        } else {
            relationship = .related
        }
        let pages: (DocumentSignature) -> String = { $0.pages > 0 ? String(localized: "\($0.pages) page\($0.pages == 1 ? "" : "s")") : "Text" }
        var differences = [
            FactDifference(label: "Pages", a: pages(sa), b: pages(sb)),
            FactDifference(label: String(localized: "Words read"), a: sa.words.formatted(), b: sb.words.formatted()),
        ]
        if fieldsDiffer {
            differences.append(FactDifference(label: String(localized: "Numbers and dates"), a: onlyA.prefix(3).joined(separator: ", ").ifEmpty("Same"),
                                              b: onlyB.prefix(3).joined(separator: ", ").ifEmpty("Same")))
        }
        differences += [
            FactDifference(label: "Format", a: sa.file.fileExtension.uppercased(), b: sb.file.fileExtension.uppercased()),
            FactDifference(label: String(localized: "File size"), a: Self.bytes(sa.file.size), b: Self.bytes(sb.file.size)),
            FactDifference(label: "Modified", a: Self.date(sa.file.snapshot.modified), b: Self.date(sb.file.snapshot.modified)),
        ]
        let shared = Int((similarity * 100).rounded(.down) / 10) * 10
        let limitation: String = switch relationship {
        case .likelyCopy: String(localized: "Only the text was compared. Images, signatures, layout and annotations were not.")
        case .editedVersion: fieldsDiffer
            ? String(localized: "Some numbers or dates differ, so these may be different documents. Check the changes before choosing.")
            : String(localized: "The wording differs in places. Check the changes before choosing.")
        case .related: String(localized: "Similar topic or template, not copies. Shown so you can find them together. Removing either does not remove a duplicate.")
        }
        let coverage = sa.complete && sb.complete ? sa.coverage : String(localized: "\(sa.coverage) and \(sb.coverage.lowercased())")
        return NearDuplicatePair(
            id: Self.pairID(sa.file.path, sb.file.path), media: .document, relationship: relationship,
            a: sa.file, b: sb.file,
            aFacts: String(localized: "\(pages(sa)) · \(sa.words.formatted()) words"),
            bFacts: String(localized: "\(pages(sb)) · \(sb.words.formatted()) words"),
            coverage: coverage,
            limitation: limitation,
            evidence: [String(localized: "Roughly \(shared)% of word sequences in common"), fieldsDiffer ? String(localized: "Numbers or dates differ") : String(localized: "Numbers and dates match")],
            differences: differences,
            analysisRevision: analysisRevision(for: .document)
        )
    }

    // MARK: Videos

    /// Track metadata, or why the video cannot be compared. Frames are decoded later, only for
    /// candidates.
    func videoFacts(_ file: FileRecord) async -> Result<VideoFacts, SimilarityGap> {
        guard let facts = await VideoAnalyzer.facts(path: file.path) else { return .failure(.videoUnreadable) }
        guard facts.duration >= thresholds.video.minimumDuration else { return .failure(.videoTooShort) }
        guard facts.width > 0 else { return .failure(.videoUnreadable) }
        return .success(facts)
    }

    public func videoPairs(_ videos: [FileRecord], control: WorkControl) async -> [NearDuplicatePair] {
        let t = thresholds.video
        var facts: [(FileRecord, VideoFacts)] = []
        for file in videos {
            guard await control.asyncCheckpoint() else { return [] }
            if case let .success(f) = await videoFacts(file) { facts.append((file, f)) }
        }
        var byDuration: [Int: [Int]] = [:]
        for (index, item) in facts.enumerated() { byDuration[Int(item.1.duration.rounded()), default: []].append(index) }
        // Durations within the tolerance round to keys at most ⌈tolerance⌉ apart.
        let span = Int(t.durationTolerance.rounded(.up))

        var hashes: [Int: [UInt64]] = [:]
        func frames(_ index: Int) async -> [UInt64]? {
            if let cached = hashes[index] { return cached }
            let value = await VideoAnalyzer.frameHashes(path: facts[index].0.path, duration: facts[index].1.duration)
            hashes[index] = value ?? []
            return value
        }

        var pairs: [NearDuplicatePair] = []
        var seen = Set<Int>()
        for (index, item) in facts.enumerated() {
            let key = Int(item.1.duration.rounded())
            for other in (-span...span).flatMap({ byDuration[key + $0] ?? [] }) where other != index {
                if control.cancel.isCancelled { return pairs }
                let a = min(index, other), b = max(index, other)
                guard seen.insert(a * facts.count + b).inserted else { continue }
                let (fa, va) = facts[a], (fb, vb) = facts[b]
                let ratioA = Double(va.width) / Double(max(1, va.height)), ratioB = Double(vb.width) / Double(max(1, vb.height))
                guard abs(va.duration - vb.duration) <= t.durationTolerance, abs(ratioA - ratioB) <= t.aspectRatioTolerance * ratioA,
                      !sameExactGroup(fa.path, fb.path), fa.snapshot.identity != fb.snapshot.identity else { continue }
                guard let ha = await frames(a), let hb = await frames(b), ha.count == 3, hb.count == 3 else { continue }
                let distances = zip(ha, hb).map { ImageAnalyzer.hammingDistance($0, $1) }
                guard distances.allSatisfy({ $0 <= t.maxFrameDistance }) else { continue }
                pairs.append(videoPair(fa, va, fb, vb, distances: distances))
            }
        }
        return pairs
    }

    func videoPair(_ fa: FileRecord, _ va: VideoFacts, _ fb: FileRecord, _ vb: VideoFacts, distances: [Int]) -> NearDuplicatePair {
        let (first, firstFacts, second, secondFacts) = fa.size >= fb.size ? (fa, va, fb, vb) : (fb, vb, fa, va)
        let tolerance = thresholds.video.durationTolerance
        let durationEvidence = tolerance == 1 ? String(localized: "Durations within one second") : String(localized: "Durations within \(tolerance.formatted()) seconds")
        return NearDuplicatePair(
            id: Self.pairID(first.path, second.path), media: .video, relationship: .likelyCopy,
            a: first, b: second,
            aFacts: String(localized: "\(firstFacts.durationText) · \(firstFacts.dimensions)"),
            bFacts: String(localized: "\(secondFacts.durationText) · \(secondFacts.dimensions)"),
            coverage: "3 frames sampled at 25%, 50% and 75%",
            limitation: String(localized: "Only 3 frames were compared. Audio, subtitles, alternate edits and endings were not checked."),
            evidence: [String(localized: "Sampled frames match closely (\(distances.map(String.init).joined(separator: ", ")) of 64 positions differ)"),
                       durationEvidence],
            differences: [
                FactDifference(label: "Duration", a: firstFacts.durationText, b: secondFacts.durationText),
                FactDifference(label: "Dimensions", a: firstFacts.dimensions, b: secondFacts.dimensions),
                FactDifference(label: String(localized: "Frame rate"), a: String(format: "%.0f fps", firstFacts.frameRate), b: String(format: "%.0f fps", secondFacts.frameRate)),
                FactDifference(label: "Codec", a: firstFacts.codec ?? "Unknown", b: secondFacts.codec ?? "Unknown"),
                FactDifference(label: String(localized: "Audio tracks"), a: "\(firstFacts.audioTracks)", b: "\(secondFacts.audioTracks)"),
                FactDifference(label: String(localized: "File size"), a: Self.bytes(first.size), b: Self.bytes(second.size)),
            ],
            analysisRevision: analysisRevision(for: .video)
        )
    }

    static func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .file) }
    static func date(_ value: Date) -> String { value.formatted(date: .abbreviated, time: .omitted) }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
