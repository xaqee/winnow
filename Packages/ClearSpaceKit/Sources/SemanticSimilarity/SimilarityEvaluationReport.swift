import Domain
import Foundation

// MARK: - Metrics

/// A proportion that always carries its denominator and a Wilson 95% interval.
/// `value` and the interval are nil when nothing was counted.
public struct EvaluationRate: Sendable, Codable, Hashable, CustomStringConvertible {
    public let numerator: Int
    public let denominator: Int
    public let value: Double?
    public let lower95: Double?
    public let upper95: Double?

    public init(_ numerator: Int, of denominator: Int) {
        precondition(numerator >= 0 && numerator <= denominator, "A rate needs 0 ≤ numerator ≤ denominator")
        self.numerator = numerator
        self.denominator = denominator
        guard denominator > 0 else {
            value = nil
            lower95 = nil
            upper95 = nil
            return
        }
        let n = Double(denominator), p = Double(numerator) / n, z = 1.959_963_984_540_054, z2 = z * z
        let scale = 1 + z2 / n
        let center = (p + z2 / (2 * n)) / scale
        let half = z * (p * (1 - p) / n + z2 / (4 * n * n)).squareRoot() / scale
        value = p
        lower95 = numerator == 0 ? 0 : max(0, center - half)
        upper95 = numerator == denominator ? 1 : min(1, center + half)
    }

    /// "75.0% (3/4, 95% CI 30.1–95.4%)", or "n/a (0/0)". Never a bare percentage.
    public var description: String {
        guard let value, let lower95, let upper95 else { return "n/a (\(numerator)/\(denominator))" }
        func pct(_ x: Double) -> String { String(format: "%.1f", x * 100) }
        return "\(pct(value))% (\(numerator)/\(denominator), 95% CI \(pct(lower95))–\(pct(upper95))%)"
    }
}

public struct RelationshipMetrics: Sendable, Codable, Hashable {
    public let relationship: SimilarityRelationship
    public let truePositives: Int
    public let falsePositives: Int
    public let falseNegatives: Int
    /// Of the scored pairs the finder called this relationship, the share people labeled the same.
    /// This is the number a person reviews before any threshold change.
    public let precision: EvaluationRate
    /// Of the scored pairs people labeled this relationship, the share the finder called the same.
    public let recall: EvaluationRate

    public init(relationship: SimilarityRelationship, truePositives: Int, falsePositives: Int, falseNegatives: Int) {
        self.relationship = relationship
        self.truePositives = truePositives
        self.falsePositives = falsePositives
        self.falseNegatives = falseNegatives
        precision = EvaluationRate(truePositives, of: truePositives + falsePositives)
        recall = EvaluationRate(truePositives, of: truePositives + falseNegatives)
    }
}

/// Scored pairs by human label (rows) and finder result (columns).
public struct ConfusionMatrix: Sendable, Codable, Hashable {
    public struct Row: Sendable, Codable, Hashable {
        public let expected: ExpectedSimilarity
        public let likelyCopy: Int
        public let editedVersion: Int
        public let related: Int
        public let none: Int

        /// `counts` in `PredictedSimilarity.allCases` order.
        public init(expected: ExpectedSimilarity, counts: [Int]) {
            precondition(counts.count == PredictedSimilarity.allCases.count)
            self.expected = expected
            likelyCopy = counts[0]
            editedVersion = counts[1]
            related = counts[2]
            none = counts[3]
        }

        public func count(_ predicted: PredictedSimilarity) -> Int {
            switch predicted {
            case .likelyCopy: likelyCopy
            case .editedVersion: editedVersion
            case .related: related
            case .noFinding: none
            }
        }

        public var total: Int { likelyCopy + editedVersion + related + none }
    }

    public let rows: [Row]

    public init(rows: [Row]) { self.rows = rows }

    public func count(expected: ExpectedSimilarity, predicted: PredictedSimilarity) -> Int {
        rows.first { $0.expected == expected }?.count(predicted) ?? 0
    }
}

public struct GapCount: Sendable, Codable, Hashable {
    public let gap: SimilarityGap
    public let count: Int

    public init(gap: SimilarityGap, count: Int) {
        self.gap = gap
        self.count = count
    }
}

/// One labeled pair: either scored (`predicted` set) or not measured (`gap` set).
public struct PairOutcome: Sendable, Codable, Hashable {
    /// 1-based position in the manifest.
    public let index: Int
    public let a: String
    public let b: String
    public let family: String?
    public let expected: ExpectedSimilarity
    /// Nil when the two files are not one known media kind.
    public let media: MediaKind?
    public let predicted: PredictedSimilarity?
    public let gap: SimilarityGap?
    /// Revision stamped on the finder's pair, including its calibration revision.
    public let analysisRevision: String?

    public init(index: Int, a: String, b: String, family: String?, expected: ExpectedSimilarity, media: MediaKind?,
                predicted: PredictedSimilarity?, gap: SimilarityGap?, analysisRevision: String?) {
        self.index = index
        self.a = a
        self.b = b
        self.family = family
        self.expected = expected
        self.media = media
        self.predicted = predicted
        self.gap = gap
        self.analysisRevision = analysisRevision
    }

    public var agrees: Bool { predicted.map { $0 == PredictedSimilarity(expected.relationship) } ?? false }
}

/// A finder result on two manifest files nobody labeled. Listed for review, never scored.
public struct UnlabeledPrediction: Sendable, Codable, Hashable {
    public let a: String
    public let b: String
    public let media: MediaKind
    public let relationship: SimilarityRelationship
    public let analysisRevision: String
}

public struct SimilarityEvaluationSummary: Sendable, Codable, Hashable {
    /// Nil covers every labeled pair.
    public let media: MediaKind?
    public let labeledPairs: Int
    /// Pairs the finder could measure; the denominator behind every count below.
    public let analyzablePairs: Int
    public let notAnalyzable: [GapCount]
    public let confusion: ConfusionMatrix
    /// Likely copy, edited version, related.
    public let relationships: [RelationshipMetrics]
    /// Pairs labeled related or different that the finder showed as a copy or an edit:
    /// the error that could lead a person to remove something unique.
    public let notDuplicatesShownAsCopyOrEdit: EvaluationRate
    public let unlabeledPredictions: Int

    public func metrics(_ relationship: SimilarityRelationship) -> RelationshipMetrics? {
        relationships.first { $0.relationship == relationship }
    }
}

// MARK: - Reports

public struct SimilarityEvaluationReport: Sendable, Codable, Hashable {
    public let manifestName: String?
    public let calibrationRevision: String
    public let thresholds: SimilarityThresholds
    /// The `analysisRevision` each media kind's pairs carry under these thresholds.
    public let analysisRevisions: [String]
    public let contentFamilies: Int
    /// Problems that stopped the evaluation. When non-empty nothing was measured.
    public let issues: [String]
    public let warnings: [String]
    public let overall: SimilarityEvaluationSummary
    public let byMedia: [SimilarityEvaluationSummary]
    public let pairs: [PairOutcome]
    public let unlabeledPredictions: [UnlabeledPrediction]

    public var wasEvaluated: Bool { issues.isEmpty }

    init(manifest: SimilarityManifest, thresholds: SimilarityThresholds, issues: [String], warnings: [String],
         outcomes: [PairOutcome], unlabeled: [UnlabeledPrediction]) {
        manifestName = manifest.name
        calibrationRevision = thresholds.calibrationRevision
        self.thresholds = thresholds
        analysisRevisions = MediaKind.allCases.map { NearDuplicateFinder.analysisRevision(for: $0, thresholds: thresholds) }
        contentFamilies = Set(manifest.pairs.compactMap { $0.family }.filter { !$0.isEmpty }).count
        self.issues = issues
        self.warnings = warnings
        overall = SimilarityEvaluation.summarize(outcomes, media: nil, unlabeledPredictions: unlabeled.count)
        byMedia = MediaKind.allCases.map { kind in
            SimilarityEvaluation.summarize(outcomes, media: kind, unlabeledPredictions: unlabeled.filter { $0.media == kind }.count)
        }
        pairs = outcomes
        unlabeledPredictions = unlabeled
    }
}

public struct SimilaritySweepReport: Sendable, Codable, Hashable {
    public static let note = "Evaluation only. No candidate is applied: the finder keeps SimilarityThresholds.conservativeDefaults "
        + "until a person reviews relationship precision, changes the values in code with a new calibrationRevision, "
        + "and records the run in Documentation/SimilarityCalibration.md."

    public let note: String
    /// Problems that stopped the sweep. When non-empty no candidate was evaluated.
    public let issues: [String]
    public let reports: [SimilarityEvaluationReport]

    init(issues: [String], reports: [SimilarityEvaluationReport]) {
        note = Self.note
        self.issues = issues
        self.reports = reports
    }
}

// MARK: - Markdown

extension SimilarityEvaluationReport {
    public func markdown() -> String {
        var out: [String] = ["# Similar-file evaluation", ""]
        out.append("- Manifest: \(manifestName ?? "unnamed")")
        out.append("- Calibration revision: `\(calibrationRevision)`")
        out.append("- Pairs are stamped: " + analysisRevisions.map { "`\($0)`" }.joined(separator: ", "))
        out.append("- Labeled pairs: \(overall.labeledPairs) in \(contentFamilies) content famil\(contentFamilies == 1 ? "y" : "ies"); "
            + "scored \(overall.analyzablePairs) of \(overall.labeledPairs)")
        out += ["", "> Review-only feature. Before any threshold change a person reviews each relationship's precision below. "
            + "Nothing in this report is applied, and a similarity is never deletion proof.", ""]
        if !issues.isEmpty {
            out += ["## Not evaluated", ""] + issues.map { "- \($0)" } + [""]
            return out.joined(separator: "\n")
        }
        if !warnings.isEmpty { out += ["Warnings:", ""] + warnings.map { "- \($0)" } + [""] }

        let paths = pairs.flatMap { [$0.a, $0.b] } + unlabeledPredictions.flatMap { [$0.a, $0.b] }
        let base = Self.commonFolder(paths)
        func show(_ path: String) -> String {
            let relative = base.isEmpty ? path : String(path.dropFirst(base.count + 1))
            return "`" + relative.replacingOccurrences(of: "`", with: "'") + "`"
        }

        for summary in [overall] + byMedia where summary.media == nil || summary.labeledPairs > 0 {
            out += Self.section(summary)
        }

        let review = pairs.filter { !$0.agrees }
        if !review.isEmpty {
            out += ["## Pairs that disagree or were not measured", ""]
            if !base.isEmpty { out += ["Paths are relative to `\(base)`.", ""] }
            out += ["| # | Family | Label | Finder | A | B |", "| ---: | --- | --- | --- | --- | --- |"]
            for pair in review {
                let finder = pair.predicted?.rawValue ?? "not measured: \(pair.gap?.explanation ?? "unknown")"
                out.append("| \(pair.index) | \(Self.cell(pair.family ?? "–")) | \(pair.expected.rawValue) | \(Self.cell(finder)) "
                    + "| \(Self.cell(show(pair.a))) | \(Self.cell(show(pair.b))) |")
            }
            out.append("")
        }
        if !unlabeledPredictions.isEmpty {
            out += ["## Finder results on pairs nobody labeled", "",
                    "\(unlabeledPredictions.count) result\(unlabeledPredictions.count == 1 ? "" : "s"), not scored. "
                        + "Label them, or confirm they are expected, before trusting precision.", ""]
            out += ["| Finder | Media | A | B |", "| --- | --- | --- | --- |"]
            for item in unlabeledPredictions.prefix(50) {
                out.append("| \(item.relationship.rawValue) | \(item.media.rawValue) | \(Self.cell(show(item.a))) | \(Self.cell(show(item.b))) |")
            }
            if unlabeledPredictions.count > 50 { out += ["", "Showing 50; the JSON format lists all."] }
            out.append("")
        }
        return out.joined(separator: "\n")
    }

    static func section(_ s: SimilarityEvaluationSummary) -> [String] {
        var out = ["## \(title(s.media))", ""]
        out.append("Scored \(s.analyzablePairs) of \(s.labeledPairs) labeled pairs. "
            + "\(s.unlabeledPredictions) finder result\(s.unlabeledPredictions == 1 ? "" : "s") on unlabeled pairs (not scored).")
        out += ["", "| Relationship | TP | FP | FN | Precision | Recall |", "| --- | ---: | ---: | ---: | --- | --- |"]
        for m in s.relationships {
            out.append("| \(m.relationship.rawValue) | \(m.truePositives) | \(m.falsePositives) | \(m.falseNegatives) | \(m.precision) | \(m.recall) |")
        }
        out += ["", "Labeled related or different, shown as a copy or edit: \(s.notDuplicatesShownAsCopyOrEdit)", ""]
        out += ["Confusion of scored pairs (rows: label, columns: finder):", "",
                "| Label | likelyCopy | editedVersion | related | none | Total |", "| --- | ---: | ---: | ---: | ---: | ---: |"]
        for row in s.confusion.rows {
            out.append("| \(row.expected.rawValue) | \(row.likelyCopy) | \(row.editedVersion) | \(row.related) | \(row.none) | \(row.total) |")
        }
        out.append("")
        if !s.notAnalyzable.isEmpty {
            out += ["Not measured (\(s.labeledPairs - s.analyzablePairs) of \(s.labeledPairs) labeled pairs):", "",
                    "| Reason | Pairs |", "| --- | ---: |"]
            out += s.notAnalyzable.map { "| \($0.gap.explanation) | \($0.count) |" }
            out.append("")
        }
        return out
    }

    static func title(_ media: MediaKind?) -> String {
        switch media {
        case nil: "All media"
        case .image: "Pictures"
        case .document: "Documents"
        case .video: "Videos"
        }
    }

    static func cell(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
    }

    /// Deepest folder shared by every path, or "" when there is none worth stripping.
    static func commonFolder(_ paths: [String]) -> String {
        guard let first = paths.first else { return "" }
        var common = (first as NSString).deletingLastPathComponent.split(separator: "/", omittingEmptySubsequences: true)
        for path in paths.dropFirst() {
            let parts = (path as NSString).deletingLastPathComponent.split(separator: "/", omittingEmptySubsequences: true)
            var shared = 0
            while shared < min(common.count, parts.count), common[shared] == parts[shared] { shared += 1 }
            common = Array(common.prefix(shared))
        }
        return common.count < 2 ? "" : "/" + common.joined(separator: "/")
    }
}

extension SimilaritySweepReport {
    public func markdown() -> String {
        var out = ["# Similar-file threshold sweep", "", "> \(note)", ""]
        if !issues.isEmpty {
            out += ["## Not evaluated", ""] + issues.map { "- \($0)" } + [""]
            return out.joined(separator: "\n")
        }
        if let first = reports.first {
            out.append("Manifest: \(first.manifestName ?? "unnamed"); \(first.overall.labeledPairs) labeled pairs in "
                + "\(first.contentFamilies) content famil\(first.contentFamilies == 1 ? "y" : "ies").")
            if !first.warnings.isEmpty { out += [""] + first.warnings.map { "- \($0)" } }
            out.append("")
        }
        out += ["| Candidate | Media | Scored | likelyCopy precision | likelyCopy recall | editedVersion precision | editedVersion recall "
            + "| related precision | related recall | Related/different shown as copy or edit | Unlabeled results |",
                "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | ---: |"]
        for report in reports {
            guard report.wasEvaluated else {
                out.append("| `\(report.calibrationRevision)` | – | not evaluated | | | | | | | | |")
                continue
            }
            for s in [report.overall] + report.byMedia where s.media == nil || s.labeledPairs > 0 {
                let cells = [SimilarityRelationship.likelyCopy, .editedVersion, .related].flatMap { r -> [String] in
                    guard let m = s.metrics(r) else { return ["–", "–"] }
                    return [m.precision.description, m.recall.description]
                }
                out.append("| `\(report.calibrationRevision)` | \(SimilarityEvaluationReport.title(s.media)) "
                    + "| \(s.analyzablePairs) of \(s.labeledPairs) | " + cells.joined(separator: " | ")
                    + " | \(s.notDuplicatesShownAsCopyOrEdit) | \(s.unlabeledPredictions) |")
            }
        }
        out += ["", "## Candidates", ""]
        for report in reports {
            let changes = report.thresholds.differences(from: .conservativeDefaults)
            let detail = report.thresholds == .conservativeDefaults ? "shipped defaults"
                : changes.isEmpty ? "same values as the shipped defaults" : changes.joined(separator: "; ")
            out.append("- `\(report.calibrationRevision)`: \(detail)")
            for issue in report.issues { out.append("  - Not evaluated: \(issue)") }
        }
        out.append("")
        return out.joined(separator: "\n")
    }
}
