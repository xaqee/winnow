import Domain
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device system language model (`SystemLanguageModel.default`)
/// used for the two bounded tasks only.
///
/// - Local only: the documented on-device model is selected explicitly. Private Cloud Compute
///   and third-party providers are never referenced; when the on-device model is unavailable
///   the provider reports why and every task returns `nil`. There is no fallback.
/// - No tools: sessions are created with an empty tool list, so the model cannot act.
/// - Minimal input: the search task sends only the cleaned phrase; the explanation task sends
///   only the category title, the file name, and the categorizer's evidence strings. Never a
///   path or file contents.
/// - Bounded authority: for search, the model only decides whether the phrase is a file search
///   and supplies category IDs when ``KeywordSearchInterpreter`` found none. Dates, sizes, names
///   and folders always come from the deterministic parser.
/// - Bounded cost: phrases over ``LocalModel/maximumPhraseLength`` are rejected, each request has
///   a timeout, and refusals, guardrail violations, decoding failures and invalid output all
///   return `nil`.
public struct SystemModelProvider: LocalModelProvider {
    public let timeout: Duration

    public init(timeout: Duration = LocalModel.defaultTimeout) {
        self.timeout = timeout
    }

    public var availability: AIAvailability {
        #if canImport(FoundationModels)
        return SystemModelBridge.availability
        #else
        return .unavailable(reason: "This build of Mac Cleaner doesn't include on-device language features.")
        #endif
    }

    /// Prompt and schema revision plus the OS release, which determines the system model
    /// version; on macOS 27 and later the model variant name is included too.
    public var modelRevision: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var revision = "\(LocalModel.revision)+apple-on-device/macos-\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        #if canImport(FoundationModels)
        if #available(macOS 27.0, *), SystemModelBridge.availability.isAvailable {
            revision += "/" + SystemLanguageModel.default.variant.displayName
        }
        #endif
        return revision
    }

    public func interpretSearch(_ phrase: String, context: SearchContext) async -> SearchInterpretation? {
        guard let input = ModelPrompts.searchInput(phrase: phrase) else { return nil }
        #if canImport(FoundationModels)
        guard SystemModelBridge.availability.isAvailable else { return nil }
        let raw = await Deadline.run(within: timeout) {
            await SystemModelBridge.searchFilter(instructions: ModelPrompts.searchInstructions, prompt: input.prompt)
        }
        guard let (draft, usedModel) = raw?.draft(phrase: input.phrase, context: context),
              let query = try? CategorySearchQuery.validated(draft, context: context), !query.isEmpty
        else { return nil }
        // Provenance: when the model only confirmed a file search, every value came from the parser.
        return usedModel
            ? SearchInterpretation(query: query, source: .onDeviceModel, modelRevision: modelRevision, context: context)
            : SearchInterpretation(query: query, source: .keywords, modelRevision: KeywordSearchInterpreter.revision, context: context)
        #else
        return nil
        #endif
    }

    public func explainCategory(_ category: CategoryID, evidence: [String], fileName: String) async -> String? {
        guard let input = ModelPrompts.explanationInput(category: category, evidence: evidence, fileName: fileName) else { return nil }
        #if canImport(FoundationModels)
        guard SystemModelBridge.availability.isAvailable else { return nil }
        let text = await Deadline.run(within: timeout) {
            await SystemModelBridge.explanation(instructions: ModelPrompts.explanationInstructions, prompt: input.prompt)
        }
        guard let text else { return nil }
        // Validated against exactly what the model was shown.
        return CategoryExplanationValidator.validate(text, category: category, evidence: input.evidence, fileName: input.fileName)
        #else
        return nil
        #endif
    }
}

#if canImport(FoundationModels)

/// The only code that touches FoundationModels.
enum SystemModelBridge {
    static var availability: AIAvailability {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            guard model.supportsLocale() else {
                return .unavailable(reason: "Apple's on-device model doesn't support this Mac's language and region settings yet.")
            }
            return .available
        case .unavailable(let reason):
            return .unavailable(reason: describe(reason))
        }
    }

    static func describe(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible:
            "This Mac doesn't support Apple Intelligence, so on-device language features are off."
        case .appleIntelligenceNotEnabled:
            "Apple Intelligence is turned off. You can turn it on in System Settings > Apple Intelligence & Siri."
        case .modelNotReady:
            "Apple's on-device model isn't ready yet. It may still be downloading."
        @unknown default:
            "Apple's on-device model isn't available right now."
        }
    }

    static func searchFilter(instructions: String, prompt: String) async -> RawModelQuery? {
        let session = LanguageModelSession(model: SystemLanguageModel.default, tools: [], instructions: Instructions(instructions))
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 100)
        do {
            let response = try await session.respond(to: Prompt(prompt), generating: GeneratedSearchFilter.self,
                                                      includeSchemaInPrompt: true, options: options)
            return RawModelQuery(isFileSearch: response.content.isFileSearch, categories: response.content.categories)
        } catch {
            // Refusals, guardrail violations, unsupported language, decoding failures,
            // missing assets and cancellation all mean "no answer".
            return nil
        }
    }

    static func explanation(instructions: String, prompt: String) async -> String? {
        let session = LanguageModelSession(model: SystemLanguageModel.default, tools: [], instructions: Instructions(instructions))
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 120)
        do {
            let response = try await session.respond(to: Prompt(prompt), generating: GeneratedExplanation.self,
                                                      includeSchemaInPrompt: true, options: options)
            return response.content.text
        } catch {
            return nil
        }
    }
}

/// Guided-generation schema for the search task. Properties are generated in declaration order,
/// so the model first decides whether this is a file search at all. There are deliberately no
/// date, size, name or folder fields (see ``ModelPrompts/searchInstructions``). The
/// output is merged with the deterministic parse by ``RawModelQuery/draft(phrase:context:)`` and
/// revalidated by ``CategorySearchQuery/validated(_:context:)``.
@Generable(description: "Which kinds of file a search request is about. It never selects anything.")
struct GeneratedSearchFilter {
    @Guide(description: "True only when the request describes files to find.")
    var isFileSearch: Bool

    @Guide(description: "Category IDs the request names or clearly means. Empty when it names no kind of file.",
           .maximumCount(3), .element(.anyOf(CategoryID.allCases.map(\.rawValue))))
    var categories: [String]
}

/// Guided-generation schema for the explanation task; the text is post-validated by
/// ``CategoryExplanationValidator``.
@Generable(description: "A short, factual explanation of why a file has a category label.")
struct GeneratedExplanation {
    @Guide(description: "One or two short sentences, under 200 characters, using only the evidence provided.")
    var text: String
}

#endif
