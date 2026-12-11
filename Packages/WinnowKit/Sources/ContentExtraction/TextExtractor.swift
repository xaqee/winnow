import AppKit
import Domain
import FileAccess
import Foundation
import NaturalLanguage
import PDFKit

/// How the text in an `ExtractedText` was obtained. Evidence built from it names the source.
public enum TextSource: String, Sendable, Hashable {
    /// Characters stored in the file: plain text, RTF, or a PDF text layer.
    case textLayer
    /// Text runs read from the XML parts of an Office Open XML or OpenDocument file.
    case documentXML
    /// On-device text recognition over a picture or rendered PDF pages.
    case textRecognition
    /// On-device text recognition over a document's embedded preview only.
    case previewRecognition

    /// Recognized text can contain recognition errors.
    public var isRecognized: Bool { self == .textRecognition || self == .previewRecognition }
}

/// Bounded text from one file, with how it was obtained and how much of the file it covers.
/// Held in memory only; never written to disk, logs or the index.
public struct ExtractedText: Sendable {
    public let text: String
    /// Pages (or slides, or sheets) read out of `totalPages`. Both are zero for formats without pages.
    public let pagesRead: Int
    public let totalPages: Int
    /// True when some of the file's text was not read: a character cap, unread pages, or a preview only.
    public let truncated: Bool
    /// True when the text is stored as characters in the file. False for a PDF whose pages
    /// carry no text layer (typically a scan), and for pictures and previews read by text recognition.
    public let hasTextLayer: Bool
    public let language: String?
    public let source: TextSource
    /// Extraction revision that produced the text, recorded with evidence derived from it.
    public let revision: String
    /// What was read and how, for display next to evidence.
    public let coverageDescription: String

    public init(text: String, pagesRead: Int = 0, totalPages: Int = 0, truncated: Bool = false, hasTextLayer: Bool = true,
                language: String? = nil, source: TextSource = .textLayer, revision: String = TextExtractor.revision,
                coverage: String? = nil) {
        self.text = text
        self.pagesRead = pagesRead
        self.totalPages = totalPages
        self.truncated = truncated
        self.hasTextLayer = hasTextLayer
        self.language = language
        self.source = source
        self.revision = revision
        coverageDescription = coverage ?? Self.coverage(source: source, characters: text.count, pagesRead: pagesRead,
                                                        totalPages: totalPages, truncated: truncated)
    }

    public var isComplete: Bool { !truncated && pagesRead == totalPages }

    static func coverage(source: TextSource, characters: Int, pagesRead: Int, totalPages: Int, truncated: Bool) -> String {
        func pages(_ verb: String) -> String {
            pagesRead == totalPages ? String(localized: "All \(totalPages) page\(totalPages == 1 ? "" : "s") \(verb)") : String(localized: "First \(pagesRead) of \(totalPages) pages \(verb)")
        }
        switch source {
        case .textLayer:
            if totalPages > 0 { return pages("compared") }
            return truncated ? String(localized: "First \(characters.formatted()) characters compared") : String(localized: "All text compared")
        case .documentXML:
            if totalPages > 0 { return pages("read") }
            return truncated ? String(localized: "First \(characters.formatted()) characters of the document text read") : String(localized: "Document text read")
        case .textRecognition:
            if totalPages > 0 { return pages("read by text recognition") }
            return truncated ? String(localized: "First \(characters.formatted()) characters read by text recognition") : String(localized: "Read by text recognition")
        case .previewRecognition:
            return String(localized: "Document preview only, read by text recognition")
        }
    }
}

/// Bounded local text extraction. Text stays in memory only for the current task and is
/// never written to disk or the index.
///
/// Plain text, RTF, PDF text layers and Office/OpenDocument XML are always read. Text
/// recognition (pictures, PDF pages without a text layer, iWork previews) runs only when the
/// caller passes `recognition` options, because it costs far more per file.
public enum TextExtractor {
    public static let revision = "text-2"
    public static let documentExtensions: Set<String> = ["pdf", "txt", "text", "md", "markdown", "rtf", "csv", "log"]

    public static func canExtract(_ ext: String, recognizingText: Bool = false) -> Bool {
        if documentExtensions.contains(ext) || OfficeTextExtractor.extensions.contains(ext) { return true }
        return recognizingText && (OfficeTextExtractor.previewExtensions.contains(ext) || ImageAnalyzer.imageExtensions.contains(ext))
    }

    public static func extract(path: String, maxPages: Int = 20, maxCharacters: Int = 20_000, maxFileSize: Int64 = 200_000_000,
                               recognition: TextRecognizer.Options? = nil) -> ExtractedText? {
        let ext = (path as NSString).pathExtension.lowercased()
        if OfficeTextExtractor.previewExtensions.contains(ext) {
            guard let recognition else { return nil }
            return OfficeTextExtractor.recognizePreview(path: path, maxCharacters: maxCharacters, maxFileSize: maxFileSize, options: recognition)
        }
        guard readableFile(path, maxFileSize: maxFileSize) != nil else { return nil }
        switch ext {
        case "pdf": return pdf(path: path, maxPages: maxPages, maxCharacters: maxCharacters, recognition: recognition)
        case "rtf": return rtf(path: path, maxCharacters: maxCharacters)
        case _ where OfficeTextExtractor.extensions.contains(ext):
            return OfficeTextExtractor.extract(path: path, maxPages: maxPages, maxCharacters: maxCharacters, maxFileSize: maxFileSize)
        case _ where ImageAnalyzer.imageExtensions.contains(ext):
            guard let recognition else { return nil }
            return TextRecognizer.recognizeImage(path: path, maxCharacters: maxCharacters, maxFileSize: maxFileSize, options: recognition)
        case _ where documentExtensions.contains(ext): return plain(path: path, maxCharacters: maxCharacters)
        default: return nil
        }
    }

    /// A regular local file within the size cap: never a symlink, a directory or a cloud placeholder.
    static func readableFile(_ path: String, maxFileSize: Int64) -> FileSnapshot? {
        guard case let .success(snapshot) = FileStat.snapshot(atPath: path), snapshot.kind == .file, !snapshot.isDataless,
              snapshot.logicalSize <= maxFileSize else { return nil }
        return snapshot
    }

    /// The PDF text layer. When it is missing and `recognition` is given, the first pages are
    /// rendered and recognized instead.
    static func pdf(path: String, maxPages: Int, maxCharacters: Int, recognition: TextRecognizer.Options?) -> ExtractedText? {
        guard let document = PDFDocument(url: URL(fileURLWithPath: path)), !document.isLocked else { return nil }
        let total = document.pageCount
        var text = ""
        var read = 0
        var truncated = false
        for index in 0..<min(total, maxPages) {
            // PDFKit autoreleases page text; drain it per page so long documents do not pile up.
            guard let pageText = autoreleasepool(invoking: { document.page(at: index).map { $0.string ?? "" } }) else { continue }
            text += pageText + "\n"
            read += 1
            if text.count >= maxCharacters {
                truncated = true
                text = String(text.prefix(maxCharacters))
                break
            }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let layer = ExtractedText(text: trimmed, pagesRead: read, totalPages: total, truncated: truncated || read < total,
                                  hasTextLayer: trimmed.count >= 20, language: language(of: trimmed))
        guard let recognition, !layer.hasTextLayer, total > 0 else { return layer }
        return TextRecognizer.recognizePages(of: document, maxPages: maxPages, maxCharacters: maxCharacters, options: recognition) ?? layer
    }

    static func rtf(path: String, maxCharacters: Int) -> ExtractedText? {
        guard let data = try? ContentReader.prefix(path: path, limit: 4 * 1024 * 1024),
              let attributed = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        else { return nil }
        let full = attributed.string
        let text = String(full.prefix(maxCharacters))
        return ExtractedText(text: text, pagesRead: 0, totalPages: 0, truncated: full.count > maxCharacters, hasTextLayer: true, language: language(of: text))
    }

    static func plain(path: String, maxCharacters: Int) -> ExtractedText? {
        let limit = maxCharacters * 4
        guard let data = try? ContentReader.prefix(path: path, limit: limit + 1) else { return nil }
        // Binary content is unsupported rather than misread as text.
        if data.prefix(4096).contains(0) { return nil }
        let decoded = String(decoding: data.prefix(limit), as: UTF8.self)
        let text = String(decoded.prefix(maxCharacters))
        return ExtractedText(text: text, pagesRead: 0, totalPages: 0, truncated: data.count > limit || decoded.count > maxCharacters,
                             hasTextLayer: true, language: language(of: text))
    }

    public static func language(of text: String) -> String? {
        guard text.count >= 40 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(2000)))
        return recognizer.dominantLanguage?.rawValue
    }

    /// Word tokens via Natural Language, keeping numbers, dates and identifiers intact.
    public static func words(in text: String, limit: Int = 6000) -> [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        var result: [String] = []
        result.reserveCapacity(min(limit, text.count / 5))
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            result.append(text[range].lowercased())
            return result.count < limit
        }
        return result
    }

    /// Amounts, long numbers and dates. Differences here are evidence that two similar
    /// documents are not interchangeable (e.g. two invoices from one template).
    public static func criticalFields(in text: String) -> Set<String> {
        let pattern = #"(\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{2})?|\d+[.,]\d{2}\b|\b\d{4,}\b|\b\d{1,2}[/.-]\d{1,2}[/.-]\d{2,4}\b)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        var fields = Set<String>()
        regex.enumerateMatches(in: text, range: range) { match, _, stop in
            if let match, let r = Range(match.range, in: text) { fields.insert(String(text[r])) }
            if fields.count >= 300 { stop.pointee = true }
        }
        return fields
    }
}
