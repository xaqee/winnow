import Domain
import Foundation

/// Optional, bounded on-device language-model enhancements (architecture section 8.7).
///
/// Exactly two tasks exist: turning a search phrase into a validated ``CategorySearchQuery``
/// and writing a short explanation of a label the rule-based categorizer already assigned.
/// Nothing in this module reads files, receives paths, exposes tools to a model, or mutates
/// anything. Every model output is validated again after generation, and every failure
/// (unavailable model, timeout, refusal, guardrail, invalid output) returns `nil`, so the
/// app falls back to ``KeywordSearchInterpreter`` or to the categorizer's own evidence.
///
/// A query, a category, or an explanation is never deletion authority.
public enum LocalModel {
    /// Prompt, generated-schema and post-validation revision. Bump whenever any of them
    /// change, and re-evaluate after OS model updates.
    public static let revision = "local-model-1"
    /// Longest search phrase accepted, in characters. Longer phrases are rejected, not cut.
    public static let maximumPhraseLength = 200
    /// Default limit for one model request.
    public static let defaultTimeout: Duration = .seconds(8)
}

/// Whether the optional on-device enhancement can run.
public enum AIAvailability: Sendable, Hashable {
    case available
    /// `reason` is plain language suitable for showing in the UI.
    case unavailable(reason: String)

    public var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    /// The plain-language reason, or `nil` when available.
    public var unavailableReason: String? {
        if case .unavailable(let reason) = self { return reason }
        return nil
    }
}

/// Reports whether on-device generative enhancement can run right now. Implementations
/// answer quickly, never start downloads, and never consider remote inference.
public protocol AIAvailabilityProvider: Sendable {
    var availability: AIAvailability { get }
}

/// The two bounded model tasks. Implementations run inference locally or not at all, never
/// pass tools to a model, and return `nil` instead of an unvalidated answer.
public protocol LocalModelProvider: AIAvailabilityProvider {
    /// Revision recorded alongside every result this provider produces.
    var modelRevision: String { get }

    /// Maps a user phrase such as "receipts from 2024" to a validated query, or `nil`.
    /// The phrase is untrusted text; only the phrase reaches the model.
    func interpretSearch(_ phrase: String, context: SearchContext) async -> SearchInterpretation?

    /// At most two short sentences on why `fileName` got `category`, using only the
    /// categorizer's `evidence`. `nil` means "show the rule evidence instead".
    func explainCategory(_ category: CategoryID, evidence: [String], fileName: String) async -> String?
}

/// Facts the caller supplies for interpreting a phrase. Nothing here is derived from the model.
public struct SearchContext: Sendable, Hashable {
    /// "Today" for relative dates such as "older than a year".
    public let now: Date
    /// Calendar (and its time zone) for year boundaries and relative dates.
    public let calendar: Calendar
    /// Locale for dates in the summary.
    public let locale: Locale
    /// Display names of the scanned locations ("Desktop", "Downloads"). A folder hint must be
    /// one of these; anything else is rejected.
    public let allowedFolderNames: [String]

    public init(now: Date = Date(), allowedFolderNames: [String] = [], calendar: Calendar = .current, locale: Locale = .current) {
        self.now = now
        self.calendar = calendar
        self.locale = locale
        self.allowedFolderNames = allowedFolderNames
    }
}

/// A validated query plus where it came from. The summary is built from the validated query,
/// never from model prose.
public struct SearchInterpretation: Sendable, Hashable {
    public enum Source: String, Sendable, Hashable {
        /// ``KeywordSearchInterpreter``: deterministic, no model involved.
        case keywords
        /// Apple's on-device system language model, revalidated.
        case onDeviceModel
    }

    public let query: CategorySearchQuery
    /// Human-readable description such as "Invoices and receipts · changed in 2024".
    public let summary: String
    public let source: Source
    public let modelRevision: String

    public init(query: CategorySearchQuery, source: Source, modelRevision: String, context: SearchContext) {
        self.query = query
        self.summary = query.summary(calendar: context.calendar, locale: context.locale)
        self.source = source
        self.modelRevision = modelRevision
    }
}

/// The provider to use when generative enhancement is off or unavailable: every task
/// returns `nil`, so the app uses its deterministic paths.
public struct NoModelProvider: LocalModelProvider {
    public let reason: String

    public init(reason: String = "On-device language model features are turned off.") {
        self.reason = reason
    }

    public var availability: AIAvailability { .unavailable(reason: reason) }
    public var modelRevision: String { "none" }

    public func interpretSearch(_ phrase: String, context: SearchContext) async -> SearchInterpretation? { nil }

    public func explainCategory(_ category: CategoryID, evidence: [String], fileName: String) async -> String? { nil }
}
