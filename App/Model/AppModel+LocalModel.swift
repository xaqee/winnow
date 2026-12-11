import Domain
import Foundation
import LocalModel

extension Preferences {
    /// Off by default: the on-device model is an optional extra, never needed for any result.
    var useLocalModel: Bool {
        get { defaults.object(forKey: "useLocalModel") as? Bool ?? false }
        nonmutating set { defaults.set(newValue, forKey: "useLocalModel") }
    }
}

extension AppModel {
    /// The on-device provider when the user turned it on; otherwise nothing model-based runs.
    var modelProvider: LocalModelProvider {
        useLocalModel ? SystemModelProvider() : NoModelProvider()
    }

    var modelAvailability: AIAvailability { SystemModelProvider().availability }

    var scannedLocationNames: [String] { core?.roots.map(\.coverage.location.displayName) ?? [] }

    /// Turns a phrase such as "receipts from 2024" into a validated filter. The keyword parser
    /// always runs; the on-device model is asked only when the user turned it on and it is available.
    func searchCategories(_ phrase: String) {
        let trimmed = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            queryTask?.cancel()
            interpretingQuery = false
            categoryQuery = nil
            return
        }
        let context = SearchContext(allowedFolderNames: scannedLocationNames)
        let provider = modelProvider
        interpretingQuery = true
        // Only the newest phrase counts: an earlier one still with the model must not win.
        queryTask?.cancel()
        queryTask = Task {
            var result: SearchInterpretation?
            if provider.availability.isAvailable {
                result = await provider.interpretSearch(trimmed, context: context)
            }
            guard !Task.isCancelled else { return }
            if result == nil { result = KeywordSearchInterpreter().interpret(trimmed, context: context) }
            interpretingQuery = false
            categoryQuery = result
            if result == nil { showToast(String(localized: "Could not understand “\(trimmed)”. Try words like “receipts from 2024”.")) }
        }
    }

    /// Files matching the active phrase across all categories, largest first.
    var queryMatches: [CategoryPrediction] {
        guard let query = categoryQuery?.query else { return [] }
        var labels: [String: Set<CategoryID>] = [:]
        var first: [String: CategoryPrediction] = [:]
        for prediction in predictions where categoryDecisions[decisionKey(prediction)] != .rejected {
            labels[prediction.file.path, default: []].insert(prediction.category)
            if first[prediction.file.path] == nil || query.categories.contains(prediction.category) { first[prediction.file.path] = prediction }
        }
        let locations = Dictionary(core?.roots.compactMap { root in root.tree.path.map { ($0, root.coverage.location.displayName) } } ?? [],
                                   uniquingKeysWith: { a, _ in a })
        return first.values.filter { prediction in
            query.matches(prediction.file, categories: labels[prediction.file.path] ?? [], locationName: locations[prediction.file.rootPath])
                && matchesSearch(prediction.file.path)
        }
        .sorted { $0.file.size > $1.file.size }
        .prefix(300)
        .map { $0 }
    }

    /// A short explanation from the on-device model, checked before it is shown. Falls back to
    /// the rule evidence; never says a file can be deleted.
    func explain(_ prediction: CategoryPrediction) {
        guard explanations[prediction.id] == nil, !explaining.contains(prediction.id) else { return }
        explaining.insert(prediction.id)
        let provider = modelProvider
        Task {
            let text = provider.availability.isAvailable
                ? await provider.explainCategory(prediction.category, evidence: [prediction.evidence], fileName: prediction.file.name) : nil
            // Results were cleared (a new scan) while the model was writing.
            guard explaining.remove(prediction.id) != nil else { return }
            explanations[prediction.id] = text.map { $0 + String(localized: " (written on this Mac; it can be wrong)") }
                ?? String(localized: "Based on: \(prediction.evidence).")
        }
    }
}
