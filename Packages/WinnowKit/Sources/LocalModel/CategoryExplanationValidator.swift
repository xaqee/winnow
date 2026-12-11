import Domain
import Foundation

/// Post-validation for model-written category explanations. An explanation describes why a
/// rule assigned a label; it never advises, never judges whether a file is needed, and never
/// adds facts the evidence does not contain. Anything doubtful is rejected so the UI shows the
/// rule evidence instead.
public enum CategoryExplanationValidator {
    public static let maximumLength = 240
    public static let maximumSentences = 2

    /// Word stems that signal removal advice or a safety judgement.
    static let forbiddenStems = ["delet", "remov", "trash", "erase", "discard", "purg", "wipe", "junk", "duplicat", "backup"]
    /// Phrases that signal advice, a safety claim, a refusal, or a link.
    static let forbiddenPhrases = [
        "safe to", "safely", "get rid", "free up", "clean up", "cleanup", "clear out", "unneeded", "unnecessary", "not needed",
        "no longer need", "don't need", "do not need", "doesn't need", "redundant", "waste", "backed up", "you should", "you can",
        "you may", "you might", "consider", "recommend", "i can't", "i cannot", "i can not", "i'm sorry", "i am sorry",
        "as an ai", "i'm unable", "i am unable", "i won't", "http", "www.", "://",
    ]

    /// The cleaned explanation, or `nil` when it must not be shown.
    ///
    /// Rejected: empty or longer than ``maximumLength`` characters, more than
    /// ``maximumSentences`` sentences, removal advice or safety judgements, refusals, links,
    /// and any number or quoted text that does not appear in the category title, file name,
    /// or evidence.
    public static func validate(_ text: String, category: CategoryID, evidence: [String], fileName: String) -> String? {
        var cleaned = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        let wrappers = CharacterSet(charactersIn: "\"“”'‘’")
        cleaned = cleaned.trimmingCharacters(in: wrappers.union(.whitespaces))
        guard !cleaned.isEmpty, cleaned.count <= maximumLength, sentenceCount(cleaned) <= maximumSentences else { return nil }
        guard cleaned.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }

        let lower = cleaned.lowercased().replacingOccurrences(of: "’", with: "'")
        if forbiddenPhrases.contains(where: { lower.contains($0) }) { return nil }
        if forbiddenStems.contains(where: { TextScan.startsWord($0, in: lower) }) { return nil }

        let source = ([category.title, fileName] + evidence).joined(separator: "\n").lowercased()
        for match in cleaned.matches(of: #/\d+/#) where !source.contains(match.output) {
            return nil
        }
        // Quoted text, in double or single quotes. An opening quote must start a word so
        // apostrophes ("file's") are not mistaken for quotes.
        for match in cleaned.matches(of: #/(?:^|\s|\()[“"‘']([^”"’']+)[”"’']/#) where !source.contains(match.output.1.lowercased()) {
            return nil
        }
        return cleaned
    }

    /// Sentence terminators followed by a space or the end, plus a trailing unterminated fragment.
    /// Periods inside numbers and file names ("10.15.32.png") do not end a sentence.
    static func sentenceCount(_ text: String) -> Int {
        let characters = Array(text)
        var count = 0
        var hasOpenSentence = false
        for (index, character) in characters.enumerated() {
            if ".!?".contains(character) {
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                if next == nil || next?.isWhitespace == true {
                    if hasOpenSentence { count += 1 }
                    hasOpenSentence = false
                    continue
                }
            }
            if !character.isWhitespace { hasOpenSentence = true }
        }
        return count + (hasOpenSentence ? 1 : 0)
    }
}
