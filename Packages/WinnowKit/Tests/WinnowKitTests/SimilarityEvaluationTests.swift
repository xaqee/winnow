import ContentExtraction
import Domain
import FileAccess
import Foundation
import SemanticSimilarity
import Testing

@Suite("Similarity evaluation")
struct SimilarityEvaluationTests {
    static func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    static let lines = (0..<120).map { "Line \($0) of the service agreement describes delivery terms and support coverage." }

    /// Agreement copies, invoices that differ only in their total, a rewritten agreement, an
    /// unrelated text and two byte-identical files.
    static func writeDocuments(_ fx: Fixture) throws {
        let body = lines.joined(separator: " ")
        try fx.write("invoice-a.txt", body + " Total due 1,240.00 EUR")
        try fx.write("invoice-b.txt", body + " Total due 1,420.00 EUR")
        try fx.write("copy-a.md", body)
        try fx.write("copy-b.txt", body + "\n")
        try fx.write("revised.txt", lines.enumerated().map {
            $0.offset % 4 == 0 ? "Clause \($0.offset) was rewritten to cover regional pricing, refunds and onboarding." : $0.element
        }.joined(separator: " "))
        try fx.write("other.txt", (0..<120).map { "Chapter \($0) explores alpine botany and the seasonal migration of mountain birds." }
            .joined(separator: " "))
        let minutes = (0..<60).map { "Minutes item \($0): the committee approved the garden budget and volunteer rota." }.joined(separator: " ")
        try fx.write("exact-a.txt", minutes)
        try fx.write("exact-b.txt", minutes)
    }

    static let documentManifest = SimilarityManifest(name: "documents", pairs: [
        .init(a: "copy-a.md", b: "copy-b.txt", label: .likelyCopy, family: "agreement"),
        .init(a: "invoice-a.txt", b: "invoice-b.txt", label: .editedVersion, family: "invoice"),
        .init(a: "copy-a.md", b: "revised.txt", label: .editedVersion, family: "agreement"),
        .init(a: "copy-a.md", b: "other.txt", label: .different, family: "agreement"),
        .init(a: "exact-a.txt", b: "exact-b.txt", label: .likelyCopy, family: "minutes", media: .document),
    ])

    // MARK: Thresholds

    @Test func defaultsAreTheShippedConstants() {
        let t = SimilarityThresholds.conservativeDefaults
        #expect(t.calibrationRevision == "uncalibrated-defaults-1")
        #expect(t.image.minimumFileSize == 30_000 && t.image.minimumPixelDimension == 64)
        #expect(t.image.candidateMaxHashDistance == 6)
        #expect(t.image.likelyCopyMaxHashDistance == 2 && t.image.featureCheckAboveHashDistance == 2)
        #expect(t.image.aspectRatioTolerance == 0.03)
        #expect(t.image.maxFeatureDistance == 0.55 && t.image.sameFeaturesBelowDistance == 0.08)
        #expect(t.image.maxBucketSize == 400 && t.image.maxCandidatesPerImage == 3)
        #expect(t.document.relatedMinSimilarity == 0.5)
        #expect(t.document.editedVersionMinSimilarity == 0.75)
        #expect(t.document.likelyCopyMinSimilarity == 0.9)
        #expect(t.document.minimumCharacters == 300 && t.document.minimumShingles == 8 && t.document.maxBucketSize == 200)
        #expect(t.document.minimumFileSize == 1_000 && t.document.maximumFileSize == 100_000_000)
        #expect(t.video.durationTolerance == 1 && t.video.minimumDuration == 1)
        #expect(t.video.maxFrameDistance == 8 && t.video.aspectRatioTolerance == 0.03 && t.video.minimumFileSize == 2_000_000)
        #expect(t.validationIssues.isEmpty)
        #expect(NearDuplicateFinder(exactGroups: []).thresholds == t)
    }

    @Test func candidatesDecodeStrictlyAndValidate() throws {
        let partial = try Self.decode(SimilarityThresholds.self,
                                      #"{"calibrationRevision": "strict-1", "document": {"likelyCopyMinSimilarity": 0.95}}"#)
        #expect(partial.document.likelyCopyMinSimilarity == 0.95)
        #expect(partial.document.editedVersionMinSimilarity == 0.75)
        #expect(partial.image == SimilarityThresholds.conservativeDefaults.image)
        #expect(partial.validationIssues.isEmpty)
        #expect(partial.differences(from: .conservativeDefaults) == ["document.likelyCopyMinSimilarity: 0.9 → 0.95"])
        #expect(try JSONDecoder().decode(SimilarityThresholds.self, from: JSONEncoder().encode(partial)) == partial)

        // A misspelled field must not silently evaluate the defaults under a new name.
        #expect(throws: DecodingError.self) {
            try Self.decode(SimilarityThresholds.self, #"{"calibrationRevision": "x-1", "document": {"likelyCopyMinSimilarty": 0.95}}"#)
        }
        #expect(throws: DecodingError.self) { try Self.decode(SimilarityThresholds.self, #"{"document": {}}"#) }

        // Changed values may not reuse the shipped name, and must stay in usable ranges.
        var reused = SimilarityThresholds.conservativeDefaults
        reused.document.likelyCopyMinSimilarity = 0.95
        #expect(reused.validationIssues.count == 1)
        var broken = SimilarityThresholds(calibrationRevision: "broken-1")
        broken.document.relatedMinSimilarity = 0.8
        broken.image.candidateMaxHashDistance = 9
        #expect(broken.validationIssues.count == 2)
        #expect(SimilarityThresholds(calibrationRevision: "has space").validationIssues.count == 1)
    }

    @Test func pairsRecordTheCalibrationRevision() throws {
        let fx = try Fixture()
        try fx.write("a.txt", Self.lines.joined(separator: " "))
        try fx.write("b.md", Self.lines.joined(separator: " ") + "\n")
        let control = WorkControl(cancel: CancellationFlag(), gate: PauseGate()) {}
        let files = [record(fx, "a.txt"), record(fx, "b.md")]

        let shipped = NearDuplicateFinder(exactGroups: []).documentPairs(files, control: control)
        #expect(shipped.map(\.analysisRevision) == ["minhash128-w4+\(TextExtractor.revision)+cal:uncalibrated-defaults-1"])
        #expect(shipped.first.flatMap { SimilarityThresholds.calibrationRevision(inAnalysisRevision: $0.analysisRevision) }
            == "uncalibrated-defaults-1")
        #expect(SimilarityThresholds.calibrationRevision(inAnalysisRevision: "minhash128-w4+text-1") == nil)
        #expect(NearDuplicateFinder(exactGroups: []).analysisRevision(for: .image) == "dhash64-v1+vnfp+cal:uncalibrated-defaults-1")
        #expect(NearDuplicateFinder(exactGroups: []).analysisRevision(for: .video) == "frames3-dhash-v1+cal:uncalibrated-defaults-1")

        let candidate = NearDuplicateFinder(exactGroups: [], thresholds: SimilarityThresholds(calibrationRevision: "candidate-1"))
        #expect(candidate.documentPairs(files, control: control).map(\.analysisRevision) == ["minhash128-w4+\(TextExtractor.revision)+cal:candidate-1"])
    }

    // MARK: Metrics

    @Test func metricsCountAgainstDenominators() throws {
        func outcome(_ index: Int, _ expected: ExpectedSimilarity, _ predicted: PredictedSimilarity?, gap: SimilarityGap? = nil,
                     media: MediaKind = .document) -> PairOutcome {
            PairOutcome(index: index, a: "/e/\(index)a.txt", b: "/e/\(index)b.txt", family: "f\(index)", expected: expected, media: media,
                        predicted: predicted, gap: gap, analysisRevision: nil)
        }
        let outcomes = [
            outcome(1, .likelyCopy, .likelyCopy),
            outcome(2, .likelyCopy, .likelyCopy),
            outcome(3, .likelyCopy, .editedVersion),
            outcome(4, .editedVersion, .likelyCopy),
            outcome(5, .editedVersion, .editedVersion),
            outcome(6, .related, .related),
            outcome(7, .different, .editedVersion),
            outcome(8, .different, .noFinding),
            outcome(9, .different, .noFinding, media: .image),
            outcome(10, .likelyCopy, nil, gap: .fileNotFound),
            outcome(11, .likelyCopy, nil, gap: .exactDuplicate),
            outcome(12, .related, nil, gap: .fileNotFound),
        ]
        let all = SimilarityEvaluation.summarize(outcomes, media: nil, unlabeledPredictions: 2)
        #expect(all.labeledPairs == 12 && all.analyzablePairs == 9 && all.unlabeledPredictions == 2)

        let copy = try #require(all.metrics(.likelyCopy))
        #expect(copy.truePositives == 2 && copy.falsePositives == 1 && copy.falseNegatives == 1)
        #expect(copy.precision == EvaluationRate(2, of: 3) && copy.recall == EvaluationRate(2, of: 3))
        let edited = try #require(all.metrics(.editedVersion))
        #expect(edited.truePositives == 1 && edited.falsePositives == 2 && edited.falseNegatives == 1)
        let related = try #require(all.metrics(.related))
        #expect(related.precision == EvaluationRate(1, of: 1) && related.recall == EvaluationRate(1, of: 1))

        #expect(all.confusion.count(expected: .editedVersion, predicted: .likelyCopy) == 1)
        #expect(all.confusion.count(expected: .different, predicted: .noFinding) == 2)
        #expect(all.confusion.rows.map(\.total) == [3, 2, 1, 3])
        #expect(all.notDuplicatesShownAsCopyOrEdit == EvaluationRate(1, of: 4))
        #expect(all.notAnalyzable == [GapCount(gap: .fileNotFound, count: 2), GapCount(gap: .exactDuplicate, count: 1)])

        let images = SimilarityEvaluation.summarize(outcomes, media: .image, unlabeledPredictions: 0)
        #expect(images.labeledPairs == 1 && images.analyzablePairs == 1)
        #expect(images.metrics(.likelyCopy)?.precision.value == nil)
        #expect(images.metrics(.likelyCopy)?.precision.description == "n/a (0/0)")

        let rate = EvaluationRate(3, of: 4)
        #expect(rate.value == 0.75)
        #expect(rate.description == "75.0% (3/4, 95% CI 30.1–95.4%)")
        #expect(EvaluationRate(0, of: 5).lower95 == 0 && EvaluationRate(5, of: 5).upper95 == 1)
    }

    // MARK: Manifest

    @Test func manifestDecodesBothShapesAndRejectsBadLabels() throws {
        let list = try Self.decode(SimilarityManifest.self,
                                   #"[{"a": "x.txt", "b": "y.txt", "label": "related", "family": "f1", "media": "document"}]"#)
        #expect(list.name == nil && list.pairs == [.init(a: "x.txt", b: "y.txt", label: .related, family: "f1", media: .document)])
        let object = try Self.decode(SimilarityManifest.self, #"{"name": "set", "pairs": [{"a": "x", "b": "y", "label": "different"}]}"#)
        #expect(object.name == "set" && object.pairs.first?.family == nil && object.pairs.first?.media == nil)

        #expect(throws: DecodingError.self) { try Self.decode(SimilarityManifest.self, #"[{"a": "x", "b": "y", "label": "duplicate"}]"#) }
        #expect(throws: DecodingError.self) {
            try Self.decode(SimilarityManifest.self, #"[{"a": "x", "b": "y", "label": "related", "media": "audio"}]"#)
        }
        #expect(throws: DecodingError.self) { try Self.decode(SimilarityManifest.self, #"[{"a": "x", "label": "related"}]"#) }
        #expect(throws: DecodingError.self) {
            try Self.decode(SimilarityManifest.self, #"[{"a": "x", "b": "y", "label": "related", "famly": "f"}]"#)
        }
    }

    @Test func unmeasurablePairsAreReportedWithAReason() async throws {
        let fx = try Fixture()
        let body = Self.lines.joined(separator: " ")
        try fx.write("doc.txt", body)
        try fx.write("doc2.txt", body + " Appendix A")
        try fx.write("notes.psd", randomData(5_000))
        try fx.write("notes2.psd", randomData(5_000, seed: 2))
        try fx.write("photo.jpg", randomData(40_000, seed: 3))
        try fx.write("photo2.jpg", randomData(40_000, seed: 4))
        try fx.write("tiny.txt", "tiny")
        try fx.write("repeated.txt", String(repeating: "a ", count: 600))
        try fx.mkdir("folder.txt")
        let manifest = SimilarityManifest(name: "gaps", pairs: [
            .init(a: "missing.txt", b: "doc.txt", label: .likelyCopy, family: "f1"),
            .init(a: "notes.psd", b: "notes2.psd", label: .likelyCopy, family: "f2"),
            .init(a: "photo.jpg", b: "photo2.jpg", label: .different, family: "f3"),
            .init(a: "tiny.txt", b: "doc.txt", label: .different, family: "f4"),
            .init(a: "photo.jpg", b: "doc.txt", label: .different, family: "f5"),
            .init(a: "doc.txt", b: "doc.txt", label: .likelyCopy, family: "f6"),
            .init(a: "folder.txt", b: "doc.txt", label: .different, family: "f7"),
            .init(a: "doc.txt", b: "doc2.txt", label: .editedVersion, family: "f8", media: .video),
            .init(a: "repeated.txt", b: "doc2.txt", label: .different, family: "f9"),
        ])
        let before = fx.metadataFingerprint()
        let report = await SimilarityEvaluation.evaluate(manifest, baseDirectory: fx.root)
        #expect(report.wasEvaluated)
        #expect(report.pairs.map(\.gap) == [.fileNotFound, .unsupportedType, .imageUnreadable, .outsideSizeLimits, .mixedMedia,
                                            .sameFile, .notRegularFile, .mediaHintMismatch, .tooLittleText])
        #expect(report.pairs.allSatisfy { $0.predicted == nil })
        #expect(report.overall.labeledPairs == 9 && report.overall.analyzablePairs == 0)
        #expect(report.overall.notAnalyzable.reduce(0) { $0 + $1.count } == 9)
        #expect(report.overall.metrics(.likelyCopy)?.precision.denominator == 0)
        #expect(fx.metadataFingerprint() == before)

        // Repeated or conflicting labels block evaluation instead of picking one.
        let repeated = SimilarityManifest(pairs: [
            .init(a: "doc.txt", b: "doc2.txt", label: .likelyCopy),
            .init(a: fx.path("doc2.txt"), b: "./doc.txt", label: .different),
        ])
        let blocked = await SimilarityEvaluation.evaluate(repeated, baseDirectory: fx.root)
        #expect(!blocked.wasEvaluated && blocked.pairs.isEmpty && blocked.issues.count == 1)
        let empty = await SimilarityEvaluation.evaluate(SimilarityManifest(pairs: []), baseDirectory: fx.root)
        #expect(!empty.wasEvaluated)
    }

    // MARK: End to end

    @Test func evaluatesTheRealFinderOverDocuments() async throws {
        let fx = try Fixture()
        try Self.writeDocuments(fx)
        let before = fx.metadataFingerprint()
        let report = await SimilarityEvaluation.evaluate(Self.documentManifest, baseDirectory: fx.root)
        #expect(report.wasEvaluated)
        // Copy found; changed total is an edit, not a copy; a rewrite is only related; unrelated
        // text is not reported; byte-identical files belong to verified duplicates.
        #expect(report.pairs.map(\.predicted) == [.likelyCopy, .editedVersion, .related, .noFinding, nil])
        #expect(report.pairs[4].gap == .exactDuplicate)
        #expect(report.pairs[0].analysisRevision == "minhash128-w4+\(TextExtractor.revision)+cal:uncalibrated-defaults-1")

        let documents = try #require(report.byMedia.first { $0.media == .document })
        #expect(documents.labeledPairs == 5 && documents.analyzablePairs == 4)
        #expect(documents.metrics(.likelyCopy)?.precision == EvaluationRate(1, of: 1))
        let edited = try #require(documents.metrics(.editedVersion))
        #expect(edited.truePositives == 1 && edited.falsePositives == 0 && edited.falseNegatives == 1)
        #expect(documents.metrics(.related)?.falsePositives == 1)
        #expect(documents.notDuplicatesShownAsCopyOrEdit == EvaluationRate(0, of: 1))
        #expect(report.byMedia.first { $0.media == .image }?.labeledPairs == 0)

        // Results on pairs nobody labeled are listed for review, never scored.
        #expect(!report.unlabeledPredictions.isEmpty)
        #expect(!report.unlabeledPredictions.contains { Set([$0.a, $0.b]) == [fx.path("exact-a.txt"), fx.path("exact-b.txt")] })
        #expect(report.unlabeledPredictions.allSatisfy { $0.analysisRevision.hasSuffix("+cal:uncalibrated-defaults-1") })

        // Every percentage printed carries its denominator.
        let markdown = report.markdown()
        #expect(markdown.contains("uncalibrated-defaults-1"))
        for line in markdown.split(separator: "\n") where line.contains("%") {
            #expect(line.contains(/\(\d+\/\d+/), "\(line)")
        }
        #expect(fx.metadataFingerprint() == before)
    }

    @Test func stricterCandidateNeverStrengthensAFinding() async throws {
        let fx = try Fixture()
        try Self.writeDocuments(fx)
        var strict = SimilarityThresholds(calibrationRevision: "strict-test-1")
        strict.document.relatedMinSimilarity = 0.95
        strict.document.editedVersionMinSimilarity = 0.97
        strict.document.likelyCopyMinSimilarity = 0.99

        let sweep = await SimilarityEvaluation.sweep(Self.documentManifest, baseDirectory: fx.root, candidates: [strict])
        #expect(sweep.issues.isEmpty)
        #expect(sweep.reports.map(\.calibrationRevision) == ["uncalibrated-defaults-1", "strict-test-1"])
        let baseline = sweep.reports[0], stricter = sweep.reports[1]

        func strength(_ predicted: PredictedSimilarity?) -> Int {
            switch predicted {
            case .likelyCopy: 3
            case .editedVersion: 2
            case .related: 1
            case .noFinding, nil: 0
            }
        }
        for (old, new) in zip(baseline.pairs, stricter.pairs) {
            #expect(strength(new.predicted) <= strength(old.predicted), "pair \(old.index)")
        }
        #expect(baseline.pairs[2].predicted == .related && stricter.pairs[2].predicted == .noFinding)
        #expect(stricter.pairs[0].predicted == .likelyCopy)
        #expect(stricter.unlabeledPredictions.count < baseline.unlabeledPredictions.count)
        #expect(stricter.pairs.compactMap(\.analysisRevision).allSatisfy { $0.hasSuffix("+cal:strict-test-1") })
        #expect(sweep.markdown().contains("document.relatedMinSimilarity: 0.5 → 0.95"))

        // Evaluating a candidate applies nothing.
        #expect(NearDuplicateFinder(exactGroups: []).thresholds == .conservativeDefaults)

        // Ambiguous or invalid candidates are refused, not evaluated.
        let duplicateNames = await SimilarityEvaluation.sweep(Self.documentManifest, baseDirectory: fx.root, candidates: [strict, strict])
        #expect(!duplicateNames.issues.isEmpty && duplicateNames.reports.isEmpty)
        var invalid = SimilarityThresholds(calibrationRevision: "invalid-1")
        invalid.image.candidateMaxHashDistance = 12
        let refused = await SimilarityEvaluation.sweep(Self.documentManifest, baseDirectory: fx.root, candidates: [invalid])
        #expect(refused.reports.count == 2 && refused.reports[0].wasEvaluated && !refused.reports[1].wasEvaluated)
    }
}
