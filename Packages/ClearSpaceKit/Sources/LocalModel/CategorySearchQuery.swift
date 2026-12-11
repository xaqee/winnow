import Domain
import Foundation

/// Unvalidated filter values from a parser or a language model. Nothing here is trusted
/// until ``CategorySearchQuery/validated(_:context:)`` accepts it.
public struct SearchQueryDraft: Sendable, Hashable {
    /// Raw category identifiers; each must be a `CategoryID` raw value.
    public var categoryIDs: [String]
    public var modifiedAfter: Date?
    public var modifiedBefore: Date?
    /// Bytes.
    public var minimumSize: Int64?
    public var nameContains: String?
    public var folderHint: String?

    public init(categoryIDs: [String] = [], modifiedAfter: Date? = nil, modifiedBefore: Date? = nil, minimumSize: Int64? = nil,
                nameContains: String? = nil, folderHint: String? = nil) {
        self.categoryIDs = categoryIDs
        self.modifiedAfter = modifiedAfter
        self.modifiedBefore = modifiedBefore
        self.minimumSize = minimumSize
        self.nameContains = nameContains
        self.folderHint = folderHint
    }

    /// True when no filter of any kind is present.
    public var isEmpty: Bool {
        categoryIDs.isEmpty && modifiedAfter == nil && modifiedBefore == nil && minimumSize == nil && nameContains == nil
            && folderHint == nil
    }
}

/// Why a draft was rejected. Any single problem rejects the whole draft.
public enum SearchQueryValidationError: Error, Sendable, Hashable {
    case unknownCategory(String)
    /// Before 1 January 1990 or more than a day in the future.
    case dateOutOfRange(Date)
    /// `modifiedAfter` is not earlier than `modifiedBefore`.
    case emptyDateRange
    /// Not positive, or larger than ``CategorySearchQuery/maximumMinimumSize``.
    case sizeOutOfRange(Int64)
    /// Empty, too long, path-like, or containing control characters.
    case invalidNameFilter(String)
    /// Not one of the caller's scanned location names.
    case folderNotAllowed(String)
}

/// A validated, read-only filter over already-indexed files. A query decides what to show;
/// it is never a cleanup selection or a reason to remove anything.
///
/// The only way to make one is ``validated(_:context:)``, so every instance satisfies the
/// bounds documented on its properties.
public struct CategorySearchQuery: Sendable, Hashable {
    /// Earliest year a date filter may refer to.
    public static let earliestYear = 1990
    /// How far into the future a date filter may reach, to absorb time-zone differences.
    public static let futureAllowance: TimeInterval = 86_400
    /// Upper bound for ``minimumSize`` (100 TB, decimal).
    public static let maximumMinimumSize: Int64 = 100_000_000_000_000
    /// Upper bound for ``nameContains``, in characters.
    public static let maximumNameLength = 64

    /// Matches files in any of these categories. Empty means "any category". Unique, in input order.
    public let categories: [CategoryID]
    /// Matches files modified on or after this instant.
    public let modifiedAfter: Date?
    /// Matches files modified strictly before this instant.
    public let modifiedBefore: Date?
    /// Matches files of at least this many bytes.
    public let minimumSize: Int64?
    /// Case- and diacritic-insensitive substring of the file name. Never a path.
    public let nameContains: String?
    /// One of the caller's allowed scanned-location names, in the caller's spelling.
    public let folderHint: String?

    private init(categories: [CategoryID], modifiedAfter: Date?, modifiedBefore: Date?, minimumSize: Int64?, nameContains: String?,
                 folderHint: String?) {
        self.categories = categories
        self.modifiedAfter = modifiedAfter
        self.modifiedBefore = modifiedBefore
        self.minimumSize = minimumSize
        self.nameContains = nameContains
        self.folderHint = folderHint
    }

    /// True when the query filters nothing.
    public var isEmpty: Bool {
        categories.isEmpty && modifiedAfter == nil && modifiedBefore == nil && minimumSize == nil && nameContains == nil
            && folderHint == nil
    }

    /// Checks every field of `draft` and returns a query only when all of them are acceptable.
    public static func validated(_ draft: SearchQueryDraft, context: SearchContext) throws(SearchQueryValidationError) -> CategorySearchQuery {
        var categories: [CategoryID] = []
        for raw in draft.categoryIDs {
            guard let id = CategoryID(rawValue: raw) else { throw .unknownCategory(raw) }
            if !categories.contains(id) { categories.append(id) }
        }

        let earliest = earliestDate(calendar: context.calendar)
        let latest = context.now.addingTimeInterval(futureAllowance)
        for date in [draft.modifiedAfter, draft.modifiedBefore].compactMap({ $0 }) {
            guard date >= earliest, date <= latest else { throw .dateOutOfRange(date) }
        }
        if let after = draft.modifiedAfter, let before = draft.modifiedBefore, after >= before {
            throw .emptyDateRange
        }

        if let size = draft.minimumSize, size <= 0 || size > maximumMinimumSize {
            throw .sizeOutOfRange(size)
        }

        var name: String?
        if let raw = draft.nameContains {
            guard let valid = validNameFilter(raw) else { throw .invalidNameFilter(raw) }
            name = valid
        }

        var folder: String?
        if let raw = draft.folderHint {
            let wanted = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !wanted.isEmpty,
                  let match = context.allowedFolderNames.first(where: {
                      $0.trimmingCharacters(in: .whitespacesAndNewlines).compare(wanted, options: [.caseInsensitive]) == .orderedSame
                  })
            else { throw .folderNotAllowed(raw) }
            folder = match
        }

        return CategorySearchQuery(categories: categories, modifiedAfter: draft.modifiedAfter, modifiedBefore: draft.modifiedBefore,
                                   minimumSize: draft.minimumSize, nameContains: name, folderHint: folder)
    }

    /// 1 January ``earliestYear`` at midnight in `calendar`'s time zone.
    public static func earliestDate(calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: earliestYear, month: 1, day: 1))
            ?? Date(timeIntervalSince1970: 631_065_600) // 31 Dec 1989 UTC, a safe lower bound for any zone
    }

    /// Whether `file` passes every filter. `fileCategories` are the file's current (not
    /// rejected) category labels; `locationName` is the display name of its scanned location.
    public func matches(_ file: FileRecord, categories fileCategories: Set<CategoryID>, locationName: String?) -> Bool {
        if !categories.isEmpty, fileCategories.isDisjoint(with: categories) { return false }
        let modified = file.snapshot.modified
        if let modifiedAfter, modified < modifiedAfter { return false }
        if let modifiedBefore, modified >= modifiedBefore { return false }
        if let minimumSize, file.size < minimumSize { return false }
        if let nameContains, file.name.range(of: nameContains, options: [.caseInsensitive, .diacriticInsensitive]) == nil {
            return false
        }
        if let folderHint {
            guard let locationName, locationName.compare(folderHint, options: [.caseInsensitive]) == .orderedSame else { return false }
        }
        return true
    }

    /// Deterministic description such as "Invoices and receipts · changed in 2024".
    public func summary(calendar: Calendar = .current, locale: Locale = .current) -> String {
        var parts = [categories.isEmpty ? "Files" : categories.map(\.title).joined(separator: ", ")]
        if let dates = dateSummary(calendar: calendar, locale: locale) { parts.append(dates) }
        if let minimumSize { parts.append("over " + Self.formatBytes(minimumSize)) }
        if let nameContains { parts.append("name contains “\(nameContains)”") }
        if let folderHint { parts.append("in \(folderHint)") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Helpers

    static func validNameFilter(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= maximumNameLength, value != ".", value != ".." else { return nil }
        guard !value.hasPrefix("~") else { return nil }
        let forbidden = CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines)
        guard value.rangeOfCharacter(from: forbidden) == nil else { return nil }
        return value
    }

    private func dateSummary(calendar: Calendar, locale: Locale) -> String? {
        func startYear(_ date: Date) -> Int? {
            let year = calendar.component(.year, from: date)
            return calendar.date(from: DateComponents(year: year, month: 1, day: 1)) == date ? year : nil
        }
        func day(_ date: Date) -> String {
            date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar,
                                            timeZone: calendar.timeZone))
        }
        switch (modifiedAfter, modifiedBefore) {
        case let (after?, before?):
            if let from = startYear(after), let to = startYear(before) {
                return to == from + 1 ? "changed in \(from)" : "changed \(from)–\(to - 1)"
            }
            return "changed between \(day(after)) and \(day(before))"
        case let (after?, nil):
            return "changed since " + (startYear(after).map(String.init) ?? day(after))
        case let (nil, before?):
            return "changed before " + (startYear(before).map(String.init) ?? day(before))
        case (nil, nil):
            return nil
        }
    }

    /// Decimal units, as Finder shows sizes: "500 MB", "1.5 GB".
    static func formatBytes(_ bytes: Int64) -> String {
        let value = Double(bytes)
        for (scale, unit) in [(1e12, "TB"), (1e9, "GB"), (1e6, "MB"), (1e3, "KB")] where value >= scale {
            let rounded = (value / scale * 10).rounded() / 10
            let text = rounded == rounded.rounded() ? String(Int64(rounded)) : String(format: "%.1f", rounded)
            return "\(text) \(unit)"
        }
        return "\(bytes) bytes"
    }
}
