import Foundation

/// Every numeric limit the similar-file finder uses to choose candidates and name a relationship.
///
/// The shipped values are hand-picked conservative defaults that have not been calibrated against a
/// labeled evaluation set; `calibrationRevision` says so and is stamped on every
/// `NearDuplicatePair.analysisRevision`. Candidate values are only ever evaluated (see
/// `SimilarityEvaluation`): nothing reads thresholds from disk or applies them at run time.
/// A threshold is never a probability, and a similarity is never deletion proof.
///
/// Fixed algorithm parameters (64-bit difference hash, 128 MinHash permutations in 32 bands, 4-word
/// shingles, 3 sampled video frames, thumbnail sizes, text extraction budgets) are not thresholds:
/// they are part of the analysis revision and change only with it.
public struct SimilarityThresholds: Sendable, Codable, Hashable {
    /// Names this set of values in results, e.g. "uncalibrated-defaults-1".
    /// Letters, digits, ".", "_" and "-" only.
    public var calibrationRevision: String
    public var image: Image
    public var document: Document
    public var video: Video

    /// Today's shipped values. Changing one is a code change that needs a recorded evaluation run
    /// (Documentation/SimilarityCalibration.md) and a new `calibrationRevision`.
    public static let conservativeDefaults = SimilarityThresholds(calibrationRevision: "uncalibrated-defaults-1")

    public init(calibrationRevision: String, image: Image = Image(), document: Document = Document(), video: Video = Video()) {
        self.calibrationRevision = calibrationRevision
        self.image = image
        self.document = document
        self.video = video
    }

    /// Pictures. Hash distances count differing bits of a 64-bit difference hash. Vision feature
    /// distances are comparable only within one feature-print request revision.
    public struct Image: Sendable, Codable, Hashable {
        /// Smaller files are not considered (bytes).
        public var minimumFileSize: Int64 = 30_000
        /// Pictures narrower or shorter than this (pixels) are not compared.
        public var minimumPixelDimension: Int = 64
        /// Largest hash distance retrieved as a candidate. At most 7: the 8-band index guarantees
        /// retrieval only up to 7 differing bits.
        public var candidateMaxHashDistance: Int = 6
        /// Allowed aspect-ratio difference, relative to one picture's ratio.
        public var aspectRatioTolerance: Double = 0.03
        /// Hash buckets with more members are skipped as uninformative (blank or flat pictures).
        public var maxBucketSize: Int = 400
        /// Each picture keeps at most this many closest candidates.
        public var maxCandidatesPerImage: Int = 3
        /// Candidates with a larger hash distance must also pass the Vision feature check
        /// when feature prints are available.
        public var featureCheckAboveHashDistance: Int = 2
        /// Largest Vision feature-print distance accepted by that check.
        public var maxFeatureDistance: Float = 0.55
        /// Largest hash distance that can be called a likely copy.
        public var likelyCopyMaxHashDistance: Int = 2
        /// Below this feature distance, same-size same-format pictures count as re-encoded
        /// rather than edited.
        public var sameFeaturesBelowDistance: Float = 0.08

        /// The conservative defaults.
        public init() {}

        enum CodingKeys: String, CodingKey {
            case minimumFileSize, minimumPixelDimension, candidateMaxHashDistance, aspectRatioTolerance, maxBucketSize
            case maxCandidatesPerImage, featureCheckAboveHashDistance, maxFeatureDistance, likelyCopyMaxHashDistance
            case sameFeaturesBelowDistance
        }

        /// Missing keys keep the conservative default; unknown keys are rejected so a misspelled
        /// field cannot silently evaluate the defaults under a new name.
        public init(from decoder: any Decoder) throws {
            try rejectUnknownKeys(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init()
            minimumFileSize = try c.decode(.minimumFileSize, or: minimumFileSize)
            minimumPixelDimension = try c.decode(.minimumPixelDimension, or: minimumPixelDimension)
            candidateMaxHashDistance = try c.decode(.candidateMaxHashDistance, or: candidateMaxHashDistance)
            aspectRatioTolerance = try c.decode(.aspectRatioTolerance, or: aspectRatioTolerance)
            maxBucketSize = try c.decode(.maxBucketSize, or: maxBucketSize)
            maxCandidatesPerImage = try c.decode(.maxCandidatesPerImage, or: maxCandidatesPerImage)
            featureCheckAboveHashDistance = try c.decode(.featureCheckAboveHashDistance, or: featureCheckAboveHashDistance)
            maxFeatureDistance = try c.decode(.maxFeatureDistance, or: maxFeatureDistance)
            likelyCopyMaxHashDistance = try c.decode(.likelyCopyMaxHashDistance, or: likelyCopyMaxHashDistance)
            sameFeaturesBelowDistance = try c.decode(.sameFeaturesBelowDistance, or: sameFeaturesBelowDistance)
        }
    }

    /// Documents. Similarities are MinHash estimates of word-shingle Jaccard overlap (0...1).
    public struct Document: Sendable, Codable, Hashable {
        /// Files outside this byte range are not considered.
        public var minimumFileSize: Int64 = 1_000
        public var maximumFileSize: Int64 = 100_000_000
        /// Extracted text shorter than this (characters) is not compared.
        public var minimumCharacters: Int = 300
        /// Documents with fewer distinct 4-word shingles are not compared.
        public var minimumShingles: Int = 8
        /// Signature buckets with more members are skipped as boilerplate.
        public var maxBucketSize: Int = 200
        /// Lowest similarity reported at all (as related content).
        public var relatedMinSimilarity: Double = 0.5
        /// Lowest similarity reported as an edited version.
        public var editedVersionMinSimilarity: Double = 0.75
        /// Lowest similarity reported as a likely copy, and only when numbers and dates also match.
        public var likelyCopyMinSimilarity: Double = 0.9

        /// The conservative defaults.
        public init() {}

        enum CodingKeys: String, CodingKey {
            case minimumFileSize, maximumFileSize, minimumCharacters, minimumShingles, maxBucketSize
            case relatedMinSimilarity, editedVersionMinSimilarity, likelyCopyMinSimilarity
        }

        public init(from decoder: any Decoder) throws {
            try rejectUnknownKeys(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init()
            minimumFileSize = try c.decode(.minimumFileSize, or: minimumFileSize)
            maximumFileSize = try c.decode(.maximumFileSize, or: maximumFileSize)
            minimumCharacters = try c.decode(.minimumCharacters, or: minimumCharacters)
            minimumShingles = try c.decode(.minimumShingles, or: minimumShingles)
            maxBucketSize = try c.decode(.maxBucketSize, or: maxBucketSize)
            relatedMinSimilarity = try c.decode(.relatedMinSimilarity, or: relatedMinSimilarity)
            editedVersionMinSimilarity = try c.decode(.editedVersionMinSimilarity, or: editedVersionMinSimilarity)
            likelyCopyMinSimilarity = try c.decode(.likelyCopyMinSimilarity, or: likelyCopyMinSimilarity)
        }
    }

    /// Videos. Frame distances count differing bits of each sampled frame's difference hash.
    public struct Video: Sendable, Codable, Hashable {
        /// Smaller files are not considered (bytes).
        public var minimumFileSize: Int64 = 2_000_000
        /// Shorter videos are not compared (seconds).
        public var minimumDuration: Double = 1
        /// Largest duration difference between candidates (seconds).
        public var durationTolerance: Double = 1
        /// Allowed aspect-ratio difference, relative to one video's ratio.
        public var aspectRatioTolerance: Double = 0.03
        /// Largest hash distance allowed for every sampled frame.
        public var maxFrameDistance: Int = 8

        /// The conservative defaults.
        public init() {}

        enum CodingKeys: String, CodingKey {
            case minimumFileSize, minimumDuration, durationTolerance, aspectRatioTolerance, maxFrameDistance
        }

        public init(from decoder: any Decoder) throws {
            try rejectUnknownKeys(CodingKeys.self, in: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init()
            minimumFileSize = try c.decode(.minimumFileSize, or: minimumFileSize)
            minimumDuration = try c.decode(.minimumDuration, or: minimumDuration)
            durationTolerance = try c.decode(.durationTolerance, or: durationTolerance)
            aspectRatioTolerance = try c.decode(.aspectRatioTolerance, or: aspectRatioTolerance)
            maxFrameDistance = try c.decode(.maxFrameDistance, or: maxFrameDistance)
        }
    }

    enum CodingKeys: String, CodingKey { case calibrationRevision, image, document, video }

    /// `calibrationRevision` is required; omitted media groups keep the conservative defaults.
    public init(from decoder: any Decoder) throws {
        try rejectUnknownKeys(CodingKeys.self, in: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            calibrationRevision: try c.decode(String.self, forKey: .calibrationRevision),
            image: try c.decode(.image, or: Image()),
            document: try c.decode(.document, or: Document()),
            video: try c.decode(.video, or: Video())
        )
    }

    // MARK: Revisions

    static let revisionMarker = "+cal:"

    /// Appends this calibration revision to an analysis revision, e.g.
    /// "dhash64-v1+vnfp" → "dhash64-v1+vnfp+cal:uncalibrated-defaults-1".
    public func stamp(_ analysisRevision: String) -> String {
        analysisRevision + Self.revisionMarker + calibrationRevision
    }

    /// The calibration revision recorded in a pair's `analysisRevision`, or nil for results made
    /// before thresholds were tracked (treat those as stale).
    public static func calibrationRevision(inAnalysisRevision revision: String) -> String? {
        guard let range = revision.range(of: revisionMarker, options: .backwards) else { return nil }
        let value = revision[range.upperBound...]
        return value.isEmpty ? nil : String(value)
    }

    // MARK: Validation

    /// Problems that make these values unsafe or misleading to evaluate. Empty when valid.
    public var validationIssues: [String] {
        var issues: [String] = []
        func check(_ ok: Bool, _ message: @autoclosure () -> String) { if !ok { issues.append(message()) } }

        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        check(!calibrationRevision.isEmpty && calibrationRevision.allSatisfy(allowed.contains),
              "calibrationRevision \"\(calibrationRevision)\" must be non-empty and use only letters, digits, \".\", \"_\" and \"-\"")
        let defaults = Self.conservativeDefaults
        check(calibrationRevision != defaults.calibrationRevision || self == defaults,
              "Changed values need their own calibrationRevision; \"\(defaults.calibrationRevision)\" names the shipped defaults")

        let i = image
        check(i.minimumFileSize >= 0, "image.minimumFileSize must not be negative")
        check(i.minimumPixelDimension >= 1, "image.minimumPixelDimension must be at least 1")
        check((0...7).contains(i.candidateMaxHashDistance),
              "image.candidateMaxHashDistance must be 0...7: the 8-band index only guarantees retrieval up to 7 bits")
        check(i.likelyCopyMaxHashDistance >= 0 && i.likelyCopyMaxHashDistance <= i.candidateMaxHashDistance,
              "image.likelyCopyMaxHashDistance must be between 0 and image.candidateMaxHashDistance")
        check((0...64).contains(i.featureCheckAboveHashDistance), "image.featureCheckAboveHashDistance must be 0...64")
        check((0...1).contains(i.aspectRatioTolerance), "image.aspectRatioTolerance must be 0...1")
        check(i.maxBucketSize >= 2, "image.maxBucketSize must be at least 2")
        check(i.maxCandidatesPerImage >= 1, "image.maxCandidatesPerImage must be at least 1")
        check(i.maxFeatureDistance.isFinite && i.maxFeatureDistance >= 0, "image.maxFeatureDistance must be a non-negative number")
        check(i.sameFeaturesBelowDistance.isFinite && i.sameFeaturesBelowDistance >= 0,
              "image.sameFeaturesBelowDistance must be a non-negative number")

        let d = document
        check(d.minimumFileSize >= 0 && d.minimumFileSize <= d.maximumFileSize,
              "document.minimumFileSize must be between 0 and document.maximumFileSize")
        check(d.minimumCharacters >= 0, "document.minimumCharacters must not be negative")
        check(d.minimumShingles >= 1, "document.minimumShingles must be at least 1")
        check(d.maxBucketSize >= 2, "document.maxBucketSize must be at least 2")
        check(d.relatedMinSimilarity > 0 && d.relatedMinSimilarity <= d.editedVersionMinSimilarity
              && d.editedVersionMinSimilarity <= d.likelyCopyMinSimilarity && d.likelyCopyMinSimilarity <= 1,
              "document similarities must satisfy 0 < related ≤ editedVersion ≤ likelyCopy ≤ 1")

        let v = video
        check(v.minimumFileSize >= 0, "video.minimumFileSize must not be negative")
        check(v.minimumDuration.isFinite && v.minimumDuration >= 0, "video.minimumDuration must be a non-negative number")
        check((0...60).contains(v.durationTolerance), "video.durationTolerance must be 0...60 seconds")
        check((0...1).contains(v.aspectRatioTolerance), "video.aspectRatioTolerance must be 0...1")
        check((0...64).contains(v.maxFrameDistance), "video.maxFrameDistance must be 0...64")
        return issues
    }

    /// Values that differ from `baseline`, as "document.likelyCopyMinSimilarity: 0.9 → 0.95".
    public func differences(from baseline: SimilarityThresholds) -> [String] {
        let mine = Self.flattened(self), theirs = Self.flattened(baseline)
        return mine.keys.filter { $0 != "calibrationRevision" && mine[$0] != theirs[$0] }.sorted()
            .map { "\($0): \(theirs[$0] ?? "–") → \(mine[$0] ?? "–")" }
    }

    static func flattened(_ thresholds: SimilarityThresholds) -> [String: String] {
        guard let data = try? JSONEncoder().encode(thresholds),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var result: [String: String] = [:]
        func walk(_ value: Any, _ prefix: String) {
            if let dictionary = value as? [String: Any] {
                for (key, child) in dictionary { walk(child, prefix.isEmpty ? key : prefix + "." + key) }
            } else {
                result[prefix] = "\(value)"
            }
        }
        walk(object, "")
        return result
    }
}

// MARK: - Strict decoding helpers

struct AnyCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?

    init(stringValue: String) {
        self.stringValue = stringValue
        intValue = nil
    }

    init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

/// Throws when an object carries keys `Key` does not define.
func rejectUnknownKeys<Key: CodingKey>(_: Key.Type, in decoder: any Decoder) throws {
    let unknown = try decoder.container(keyedBy: AnyCodingKey.self).allKeys.map(\.stringValue)
        .filter { Key(stringValue: $0) == nil }.sorted()
    guard unknown.isEmpty else {
        throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                debugDescription: "Unknown key\(unknown.count == 1 ? "" : "s"): \(unknown.joined(separator: ", "))"))
    }
}

extension KeyedDecodingContainer {
    func decode<T: Decodable>(_ key: Key, or fallback: T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? fallback
    }
}
