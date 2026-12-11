import Domain
import Foundation
import SemanticSimilarity

/// `clearspace-similarity-eval --manifest pairs.json [--sweep candidates.json] [--format markdown|json]`
///
/// Measures the similar-file finder against a labeled manifest and prints the report. Read-only:
/// it reads the manifest, the sweep file and the listed files, and writes only to standard output.
/// It never changes the shipped thresholds.
@main
struct SimilarityEvalCommand {
    static let usage = """
        Usage: clearspace-similarity-eval --manifest <pairs.json> [--sweep <candidates.json>] [--format markdown|json]

          --manifest  Labeled pairs: a JSON list of {"a", "b", "label", "family"?, "media"?}, or
                      {"name": "...", "pairs": [...]}. Labels: likelyCopy, editedVersion, related, different.
                      Relative paths resolve against the manifest's folder.
          --sweep     Candidate thresholds: a JSON list (or {"candidates": [...]}) of objects with a
                      required "calibrationRevision" and any "image", "document" or "video" fields to
                      change. The shipped defaults are always evaluated first as the baseline.
          --format    markdown (default) or json.

        Read-only. Prints a report; never applies thresholds. See Documentation/SimilarityCalibration.md.
        """

    enum Format: String { case markdown, json }

    struct Options {
        var manifest: String
        var sweep: String?
        var format: Format
    }

    struct UsageError: Error { let message: String }

    /// `{"candidates": [...]}` or a bare list.
    struct SweepFile: Decodable {
        let candidates: [SimilarityThresholds]

        enum CodingKeys: String, CodingKey { case candidates }

        init(from decoder: any Decoder) throws {
            if var list = try? decoder.unkeyedContainer() {
                var result: [SimilarityThresholds] = []
                while !list.isAtEnd { result.append(try list.decode(SimilarityThresholds.self)) }
                candidates = result
            } else {
                candidates = try decoder.container(keyedBy: CodingKeys.self).decode([SimilarityThresholds].self, forKey: .candidates)
            }
        }
    }

    static func main() async {
        let options: Options
        do {
            options = try parse(Array(CommandLine.arguments.dropFirst()))
        } catch let error as UsageError {
            fail(error.message + "\n\n" + usage, code: 2)
        } catch {
            fail("\(error)", code: 2)
        }

        let manifestURL = URL(fileURLWithPath: options.manifest)
        let manifest: SimilarityManifest
        do {
            manifest = try JSONDecoder().decode(SimilarityManifest.self, from: Data(contentsOf: manifestURL))
        } catch {
            fail("Could not read manifest \(options.manifest): \(describe(error))", code: 1)
        }
        let base = manifestURL.deletingLastPathComponent().path

        if let sweepPath = options.sweep {
            let candidates: [SimilarityThresholds]
            do {
                // Decoding the whole list first surfaces typos before any file is analyzed.
                candidates = try JSONDecoder().decode(SweepFile.self, from: Data(contentsOf: URL(fileURLWithPath: sweepPath))).candidates
            } catch {
                fail("Could not read sweep \(sweepPath): \(describe(error))", code: 1)
            }
            let report = await SimilarityEvaluation.sweep(manifest, baseDirectory: base, candidates: candidates)
            emit(options.format == .json ? json(report) : report.markdown())
            exit(report.issues.isEmpty && report.reports.allSatisfy(\.wasEvaluated) ? 0 : 1)
        } else {
            let report = await SimilarityEvaluation.evaluate(manifest, baseDirectory: base)
            emit(options.format == .json ? json(report) : report.markdown())
            exit(report.wasEvaluated ? 0 : 1)
        }
    }

    static func parse(_ arguments: [String]) throws -> Options {
        var manifest: String?
        var sweep: String?
        var format = Format.markdown
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--help", "-h":
                print(usage)
                exit(0)
            case "--manifest", "--sweep", "--format":
                guard let value = iterator.next(), !value.hasPrefix("--") else { throw UsageError(message: "\(argument) needs a value") }
                switch argument {
                case "--manifest": manifest = value
                case "--sweep": sweep = value
                default:
                    guard let parsed = Format(rawValue: value) else { throw UsageError(message: "--format must be markdown or json") }
                    format = parsed
                }
            default:
                throw UsageError(message: "Unknown argument \(argument)")
            }
        }
        guard let manifest else { throw UsageError(message: "--manifest is required") }
        return Options(manifest: manifest, sweep: sweep, format: format)
    }

    static func json(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case let DecodingError.dataCorrupted(context), let DecodingError.typeMismatch(_, context),
             let DecodingError.valueNotFound(_, context):
            return context.debugDescription + at(context.codingPath)
        case let DecodingError.keyNotFound(key, context):
            return "missing \"\(key.stringValue)\"" + at(context.codingPath)
        default:
            return error.localizedDescription
        }
    }

    static func at(_ path: [any CodingKey]) -> String {
        path.isEmpty ? "" : " at " + path.map { $0.intValue.map { "[\($0)]" } ?? "." + $0.stringValue }.joined()
    }

    static func emit(_ text: String) {
        FileHandle.standardOutput.write(Data((text.hasSuffix("\n") ? text : text + "\n").utf8))
    }

    static func fail(_ message: String, code: Int32) -> Never {
        FileHandle.standardError.write(Data(("clearspace-similarity-eval: " + message + "\n").utf8))
        exit(code)
    }
}
