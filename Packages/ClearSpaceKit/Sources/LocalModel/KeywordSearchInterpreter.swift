import Domain
import Foundation

/// Deterministic, model-free phrase parser producing a validated ``CategorySearchQuery``. The
/// app uses it whenever the model is unavailable or returns `nil`, and ``SystemModelProvider``
/// uses it for every date and size, so those never depend on model output.
///
/// Understood: category words and synonyms ("receipt", "invoice", "screenshot", "video",
/// "installer", "archive", "photo", "scan", ...), years ("2024", "before 2020",
/// "2022 to 2024", "this year", "last year"), ages ("older than 2 years",
/// "over 6 months old", "in the last 30 days"), sizes ("over 500 MB", "bigger than 1 GB",
/// decimal units as Finder shows them), quoted name text (`named "tax"`), and the caller's
/// scanned location names ("on my desktop"). Everything else is ignored. A phrase that
/// yields no filter, or a filter that fails validation, returns `nil`.
public struct KeywordSearchInterpreter: Sendable {
    /// Parser revision recorded as the interpretation's `modelRevision`.
    public static let revision = "keywords-1"

    public init() {}

    public func interpret(_ phrase: String, context: SearchContext) -> SearchInterpretation? {
        guard let draft = draft(for: phrase, context: context),
              let query = try? CategorySearchQuery.validated(draft, context: context), !query.isEmpty
        else { return nil }
        return SearchInterpretation(query: query, source: .keywords, modelRevision: Self.revision, context: context)
    }

    /// The unvalidated filter values found in `phrase`, or `nil` when none were found or
    /// the phrase is longer than ``LocalModel/maximumPhraseLength``.
    public func draft(for phrase: String, context: SearchContext) -> SearchQueryDraft? {
        guard phrase.count <= LocalModel.maximumPhraseLength else { return nil }
        var draft = SearchQueryDraft()

        // Quoted text keeps its case and is removed before anything else reads the phrase.
        var original = phrase
        if let match = original.firstMatch(of: #/["“”]([^"“”]{1,100})["“”]/#) {
            draft.nameContains = String(match.output.1)
            original.replaceSubrange(match.range, with: " ")
        }
        var text = TextScan.normalize(original)
        if draft.nameContains == nil, let name = TextScan.consume(#"\b(?:named|called)\s+([^\s"]+)"#, in: &text)?.first ?? nil,
           !["like", "something", "a", "an", "the"].contains(name) {
            draft.nameContains = name
        }

        draft.minimumSize = Self.consumeSize(&text)
        Self.consumeDates(&text, context: context, into: &draft)
        draft.categoryIDs = Self.consumeCategories(&text).map(\.rawValue)
        draft.folderHint = Self.findFolder(in: text, allowed: context.allowedFolderNames)

        draft = draft.droppingUnreachedUpperBound(context: context)
        return draft.isEmpty ? nil : draft
    }

    // MARK: - Sizes

    private static func consumeSize(_ text: inout String) -> Int64? {
        let pattern = #"(?:\bover|\babove|\bmore than|\bgreater than|\bbigger than|\blarger than|\bat least|\bexceeding|>=?)\s*"#
            + #"(\d{1,7}(?:\.\d{1,3})?)\s*(kb|mb|gb|tb|gigs?|kilobytes?|megabytes?|gigabytes?|terabytes?)\b"#
        guard let groups = TextScan.consume(pattern, in: &text), let number = groups[0].flatMap(Double.init), let unit = groups[1] else {
            return nil
        }
        let scale: Double = switch unit.prefix(1) {
        case "k": 1e3
        case "m": 1e6
        case "g": 1e9
        default: 1e12
        }
        let bytes = (number * scale).rounded()
        guard bytes.isFinite, bytes < 9e18 else { return nil }
        return Int64(bytes)
    }

    // MARK: - Dates

    private static let numberWords: [String: Int] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "ten": 10, "eleven": 11, "twelve": 12,
    ]
    private static let count = #"(\d{1,3}|an?|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)"#
    private static let unit = #"(day|week|month|year)s?"#

    private static func consumeDates(_ text: inout String, context: SearchContext, into draft: inout SearchQueryDraft) {
        let calendar = context.calendar
        let now = context.now
        func ago(_ amount: String?, _ unit: String?) -> Date? {
            guard let unit else { return nil }
            let n = amount.map { numberWords[$0] ?? Int($0) ?? 0 } ?? 1
            guard n > 0 else { return nil }
            return switch unit {
            case "day": calendar.date(byAdding: .day, value: -n, to: now)
            case "week": calendar.date(byAdding: .day, value: -7 * n, to: now)
            case "month": calendar.date(byAdding: .month, value: -n, to: now)
            default: calendar.date(byAdding: .year, value: -n, to: now)
            }
        }
        func yearStart(_ year: Int) -> Date? { calendar.date(from: DateComponents(year: year, month: 1, day: 1)) }
        func before(_ date: Date?) {
            guard let date else { return }
            draft.modifiedBefore = min(draft.modifiedBefore ?? date, date)
        }
        func after(_ date: Date?) {
            guard let date else { return }
            draft.modifiedAfter = max(draft.modifiedAfter ?? date, date)
        }

        // Ages: "older than 2 years", "over 6 months old".
        if let g = TextScan.consume(#"\bolder than\s+"# + count + #"\s+"# + unit + #"(?:\s+old)?\b"#, in: &text) { before(ago(g[0], g[1])) }
        if let g = TextScan.consume(#"\b(?:over|more than|at least)\s+"# + count + #"\s+"# + unit + #"\s+old\b"#, in: &text) {
            before(ago(g[0], g[1]))
        }
        // Recency: "in the last 30 days", "within the past month", "newer than a week", "last 2 weeks".
        if let g = TextScan.consume(#"\b(?:in|within|from|during|over)\s+the\s+(?:last|past)\s+(?:"# + count + #"\s+)?"# + unit + #"\b"#, in: &text) {
            after(ago(g[0], g[1]))
        }
        if let g = TextScan.consume(#"\b(?:newer than|less than|under)\s+"# + count + #"\s+"# + unit + #"(?:\s+old)?\b"#, in: &text) {
            after(ago(g[0], g[1]))
        }
        if let g = TextScan.consume(#"\b(?:last|past)\s+"# + count + #"\s+"# + unit + #"\b"#, in: &text) { after(ago(g[0], g[1])) }

        let thisYear = calendar.component(.year, from: now)
        if TextScan.consume(#"\bthis year\b"#, in: &text) != nil { after(yearStart(thisYear)) }
        if TextScan.consume(#"\blast year\b"#, in: &text) != nil {
            after(yearStart(thisYear - 1))
            before(yearStart(thisYear))
        }

        // Years: "2022 to 2024", then a single "2024" with an optional modifier.
        let year = #"(19\d{2}|20\d{2})"#
        if let g = TextScan.consume(#"\b(?:from\s+|between\s+)?"# + year + #"\s*(?:-|–|to|and|through|until)\s*"# + year + #"\b"#, in: &text),
           let first = g[0].flatMap(Int.init), let second = g[1].flatMap(Int.init) {
            after(yearStart(min(first, second)))
            before(yearStart(max(first, second) + 1))
        } else if let g = TextScan.consume(#"\b(?:(before|after|since|until|from|in|during)\s+)?"# + year + #"\b"#, in: &text),
                  let value = g[1].flatMap(Int.init) {
            switch g[0] {
            case "before": before(yearStart(value))
            case "after": after(yearStart(value + 1))
            case "since": after(yearStart(value))
            case "until": before(yearStart(value + 1))
            default:
                after(yearStart(value))
                before(yearStart(value + 1))
            }
        }
    }

    // MARK: - Categories and folders

    /// Lowercase synonyms per category. Plurals ("s", "es") are matched automatically.
    static let synonyms: [(CategoryID, [String])] = [
        (.screenshots, ["screenshot", "screen shot", "screen grab", "screengrab", "screen capture", "screencap", "screen cap"]),
        (.receipts, ["receipt", "invoice", "bill", "rechnung", "factura", "facture", "quittung", "fattura"]),
        (.scans, ["scan", "scanned", "scanned page", "scanned document"]),
        (.photos, ["photo", "photograph", "picture", "pic", "selfie", "camera photo", "camera roll"]),
        (.workDocuments, ["work document", "word document", "office document", "presentation", "spreadsheet", "slide deck",
                          "slideshow", "keynote", "powerpoint", "excel file", "word file", "docx", "pptx", "xlsx"]),
        (.installers, ["installer", "dmg", "pkg", "disk image", "setup file", "install file"]),
        (.archives, ["archive", "zip", "zip file", "zipped file", "compressed file", "rar", "tarball", "7z"]),
        (.videos, ["video", "movie", "screen recording", "recording", "clip", "film", "footage", "mov", "mp4"]),
    ]

    private static func consumeCategories(_ text: inout String) -> [CategoryID] {
        // Longest synonyms first so "scanned document" wins over "scanned" and "screen recording" over "recording".
        let terms = synonyms.flatMap { id, words in words.map { (id, $0) } }.sorted { $0.1.count > $1.1.count }
        var found: [(offset: Int, id: CategoryID)] = []
        for (id, term) in terms {
            for variant in [term + "es", term + "s", term] {
                while let range = TextScan.wordRange(of: variant, in: text) {
                    found.append((text.distance(from: text.startIndex, to: range.lowerBound), id))
                    text.replaceSubrange(range, with: String(repeating: " ", count: text[range].count))
                }
            }
        }
        var ordered: [CategoryID] = []
        for (_, id) in found.sorted(by: { $0.offset < $1.offset }) where !ordered.contains(id) {
            ordered.append(id)
        }
        return ordered
    }

    private static func findFolder(in text: String, allowed: [String]) -> String? {
        let candidates = allowed.sorted { $0.count > $1.count }
        return candidates.first { name in
            let needle = TextScan.normalize(name)
            return !needle.isEmpty && TextScan.wordRange(of: needle, in: text) != nil
        }
    }
}

extension SearchQueryDraft {
    /// An upper date bound that falls after now but no later than the end of the current
    /// year cannot exclude any existing file ("from 2026" in 2026), so it is dropped rather
    /// than failing the future-date check. Any other future bound is left for validation to reject.
    func droppingUnreachedUpperBound(context: SearchContext) -> SearchQueryDraft {
        var copy = self
        let year = context.calendar.component(.year, from: context.now)
        if let before = modifiedBefore, before > context.now,
           let nextYear = context.calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)), before <= nextYear {
            copy.modifiedBefore = nil
        }
        return copy
    }
}
