import CoreGraphics
import FileAccess
import Foundation
import ImageIO
import PDFKit

/// Bounded, read-only text from Office Open XML (.docx, .xlsx, .pptx) and OpenDocument
/// (.odt, .ods, .odp) containers, and preview-based reading of iWork files.
///
/// Office and OpenDocument text comes from the container's XML parts through `ZipArchive`
/// and `XMLParser`, with external entities off and DTDs refused. iWork keeps its text in
/// proprietary `.iwa` streams, which are deliberately not parsed: only the embedded preview
/// is read, by text recognition, and the coverage says so.
public enum OfficeTextExtractor {
    public static let revision = "office-xml-1"
    public static let previewRevision = "iwork-preview-1"
    public static let extensions: Set<String> = ["docx", "xlsx", "pptx", "odt", "ods", "odp"]
    public static let previewExtensions: Set<String> = ["pages", "numbers", "key"]
    /// Most bytes of one XML part that are inflated and parsed; longer parts are read as a prefix.
    public static let maxPartBytes = 8 << 20
    /// Largest embedded preview that is decoded.
    public static let maxPreviewBytes = 16 << 20

    /// Text of a .docx, .xlsx, .pptx, .odt, .ods or .odp file. `maxPages` bounds slides and
    /// worksheets. Returns nil for unreadable, malformed, encrypted or out-of-limit containers.
    public static func extract(path: String, maxPages: Int = 20, maxCharacters: Int = 20_000, maxFileSize: Int64 = 200_000_000,
                               limits: ZipArchive.Limits = ZipArchive.Limits()) -> ExtractedText? {
        guard TextExtractor.readableFile(path, maxFileSize: maxFileSize) != nil,
              let archive = try? ZipArchive(path: path, limits: limits) else { return nil }
        let budget = max(0, maxCharacters)
        switch (path as NSString).pathExtension.lowercased() {
        case "docx": return word(archive, maxCharacters: budget)
        case "xlsx": return workbook(archive, maxPages: maxPages, maxCharacters: budget)
        case "pptx": return presentation(archive, maxPages: maxPages, maxCharacters: budget)
        case "odt", "ods", "odp": return openDocument(archive, maxCharacters: budget)
        default: return nil
        }
    }

    static func word(_ archive: ZipArchive, maxCharacters: Int) -> ExtractedText? {
        guard let entry = archive.entry(named: "word/document.xml"),
              let part = read(entry, in: archive, rules: .word, maxCharacters: maxCharacters) else { return nil }
        let text = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let coverage = part.truncated ? String(localized: "First \(text.count.formatted()) characters of the body text read") : String(localized: "Body text read")
        return documentText(text, truncated: part.truncated, coverage: coverage)
    }

    /// Shared strings hold every text cell Excel writes; worksheets are read only for
    /// inline strings when a writer left no shared-strings part.
    static func workbook(_ archive: ZipArchive, maxPages: Int, maxCharacters: Int) -> ExtractedText? {
        if let entry = archive.entry(named: "xl/sharedStrings.xml") {
            guard let part = read(entry, in: archive, rules: .sharedStrings, maxCharacters: maxCharacters) else { return nil }
            let text = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let coverage = part.truncated
                ? String(localized: "First \(text.count.formatted()) characters of text cells read")
                : String(localized: "Text cells read; numbers and formulas not read")
            return documentText(text, truncated: part.truncated, coverage: coverage)
        }
        let sheets = numberedParts(in: archive, prefix: "xl/worksheets/sheet", suffix: ".xml")
        guard !sheets.isEmpty else { return nil }
        let result = readParts(sheets, maxPages: maxPages, in: archive, rules: .inlineStrings, maxCharacters: maxCharacters)
        let coverage = result.read == sheets.count && !result.truncated
            ? String(localized: "Text cells of all \(sheets.count) sheet\(sheets.count == 1 ? "" : "s") read; numbers not read")
            : String(localized: "Text cells of the first \(result.read) of \(sheets.count) sheets read; numbers not read")
        return documentText(result.text, pagesRead: result.read, totalPages: sheets.count, truncated: result.truncated, coverage: coverage)
    }

    /// Slides in file-name order (slide1, slide2, … slide10). Speaker notes are not read.
    static func presentation(_ archive: ZipArchive, maxPages: Int, maxCharacters: Int) -> ExtractedText? {
        let slides = numberedParts(in: archive, prefix: "ppt/slides/slide", suffix: ".xml")
        let result = readParts(slides, maxPages: maxPages, in: archive, rules: .slide, maxCharacters: maxCharacters)
        let coverage: String
        if slides.isEmpty {
            coverage = String(localized: "The presentation has no slides")
        } else if result.read < slides.count {
            coverage = String(localized: "First \(result.read) of \(slides.count) slides read")
        } else if result.truncated {
            coverage = String(localized: "First \(result.text.count.formatted()) characters of \(slides.count) slides read")
        } else {
            coverage = String(localized: "All \(slides.count) slide\(slides.count == 1 ? "" : "s") read")
        }
        return documentText(result.text, pagesRead: result.read, totalPages: slides.count, truncated: result.truncated, coverage: coverage)
    }

    static func openDocument(_ archive: ZipArchive, maxCharacters: Int) -> ExtractedText? {
        guard let entry = archive.entry(named: "content.xml"),
              let part = read(entry, in: archive, rules: .openDocument, maxCharacters: maxCharacters) else { return nil }
        let text = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return documentText(text, truncated: part.truncated, coverage: nil)
    }

    static func documentText(_ text: String, pagesRead: Int = 0, totalPages: Int = 0, truncated: Bool, coverage: String?) -> ExtractedText {
        ExtractedText(text: text, pagesRead: pagesRead, totalPages: totalPages, truncated: truncated || pagesRead < totalPages,
                      hasTextLayer: true, language: TextExtractor.language(of: text), source: .documentXML, revision: revision,
                      coverage: coverage)
    }

    struct PartText {
        var text: String
        var truncated: Bool
    }

    static func read(_ entry: ZipArchive.Entry, in archive: ZipArchive, rules: XMLTextRules, maxCharacters: Int) -> PartText? {
        guard let data = try? archive.contents(of: entry, prefix: maxPartBytes),
              let collected = XMLTextCollector.collect(data, rules: rules, maxCharacters: maxCharacters) else { return nil }
        return PartText(text: collected.text, truncated: collected.reachedLimit || data.count < entry.uncompressedSize)
    }

    /// Reads parts in order until pages or characters run out, stopping at the first part
    /// that cannot be read so "first N" stays true.
    static func readParts(_ parts: [ZipArchive.Entry], maxPages: Int, in archive: ZipArchive, rules: XMLTextRules,
                          maxCharacters: Int) -> (text: String, read: Int, truncated: Bool) {
        var text = ""
        var partsRead = 0
        var truncated = false
        for entry in parts.prefix(max(0, maxPages)) {
            let room = maxCharacters - text.count
            guard room > 0 else {
                truncated = true
                break
            }
            guard let part = read(entry, in: archive, rules: rules, maxCharacters: room) else { break }
            let piece = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { text += (text.isEmpty ? "" : "\n") + piece }
            partsRead += 1
            if part.truncated {
                truncated = true
                break
            }
        }
        return (String(text.prefix(maxCharacters)), partsRead, truncated)
    }

    /// Entries named `prefix` + a decimal number + `suffix`, in numeric order.
    static func numberedParts(in archive: ZipArchive, prefix: String, suffix: String) -> [ZipArchive.Entry] {
        archive.entries.compactMap { entry -> (Int, ZipArchive.Entry)? in
            guard entry.name.hasPrefix(prefix), entry.name.hasSuffix(suffix),
                  entry.name.count > prefix.count + suffix.count else { return nil }
            let digits = entry.name.dropFirst(prefix.count).dropLast(suffix.count)
            guard digits.count <= 6, digits.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(digits) else { return nil }
            return (number, entry)
        }
        .sorted { $0.0 < $1.0 }
        .map(\.1)
    }

    // MARK: iWork previews

    /// Text recognized in the preview an iWork file carries (single-file ZIP or package
    /// folder). The document's own `.iwa` content is never parsed.
    public static func recognizePreview(path: String, maxCharacters: Int = 20_000, maxFileSize: Int64 = 200_000_000,
                                        options: TextRecognizer.Options = TextRecognizer.Options()) -> ExtractedText? {
        guard case let .success(snapshot) = FileStat.snapshot(atPath: path), !snapshot.isDataless else { return nil }
        let preview: Data?
        switch snapshot.kind {
        case .file:
            guard snapshot.logicalSize <= maxFileSize, let archive = try? ZipArchive(path: path) else { return nil }
            preview = previewData(in: archive)
        case .directory:
            preview = previewData(inPackage: path)
        default:
            return nil
        }
        guard let preview, let result = recognize(preview: preview, maxCharacters: maxCharacters, options: options) else { return nil }
        let unit = switch (path as NSString).pathExtension.lowercased() {
        case "key": "slide"
        case "numbers": "sheet"
        default: "page"
        }
        var coverage = String(localized: "First \(unit) preview only, read by text recognition")
        if result.truncated { coverage += ", first \(result.text.count.formatted()) characters kept" }
        return ExtractedText(text: result.text, truncated: true, hasTextLayer: false, language: TextExtractor.language(of: result.text),
                             source: .previewRecognition, revision: previewRevision + "+" + TextRecognizer.revision(for: options),
                             coverage: coverage)
    }

    /// Modern iWork files carry `preview.jpg`; iWork '09 files carry a QuickLook folder.
    static let previewCandidates = ["preview.jpg", "QuickLook/Preview.pdf", "preview-web.jpg", "QuickLook/Thumbnail.jpg"]

    static func previewData(in archive: ZipArchive) -> Data? {
        for name in previewCandidates {
            guard let entry = archive.entry(named: name), entry.uncompressedSize <= maxPreviewBytes,
                  let data = try? archive.contents(of: entry) else { continue }
            return data
        }
        return nil
    }

    /// Package folders are read only through real subfolders and regular files.
    static func previewData(inPackage path: String) -> Data? {
        for name in previewCandidates {
            var current = path
            var isReal = true
            for component in name.split(separator: "/").dropLast() {
                current += "/" + component
                guard case let .success(folder) = FileStat.snapshot(atPath: current), folder.kind == .directory else {
                    isReal = false
                    break
                }
            }
            let file = path + "/" + name
            guard isReal, TextExtractor.readableFile(file, maxFileSize: Int64(maxPreviewBytes)) != nil,
                  let data = try? ContentReader.prefix(path: file, limit: maxPreviewBytes) else { continue }
            return data
        }
        return nil
    }

    static func recognize(preview: Data, maxCharacters: Int, options: TextRecognizer.Options) -> TextRecognizer.Recognition? {
        if preview.starts(with: Data("%PDF".utf8)) {
            guard let document = PDFDocument(data: preview), !document.isLocked else { return nil }
            return TextRecognizer.recognizedPages(of: document, maxPages: 1, maxCharacters: maxCharacters, options: options)
        }
        guard let source = CGImageSourceCreateWithData(preview as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return TextRecognizer.recognize(source, maxCharacters: maxCharacters, options: options)
    }
}

/// Which elements of one XML vocabulary carry text. Names are local (prefix-free).
struct XMLTextRules {
    /// Character data is collected only inside these elements.
    let text: Set<String>
    /// Subtrees that never contribute text: formatting properties, phonetic guides,
    /// deleted or alternate-content copies, comments.
    let skip: Set<String>
    /// Elements whose end finishes a line.
    let lineEnds: Set<String>
    let tabs: Set<String>
    let breaks: Set<String>
    let spaces: Set<String>

    static let word = XMLTextRules(text: ["t"], skip: ["pPr", "rPr", "sectPr", "Fallback", "moveFrom", "del"],
                                   lineEnds: ["p"], tabs: ["tab"], breaks: ["br", "cr"], spaces: [])
    static let sharedStrings = XMLTextRules(text: ["t"], skip: ["rPh", "phoneticPr"], lineEnds: ["si"], tabs: [], breaks: [], spaces: [])
    static let inlineStrings = XMLTextRules(text: ["t"], skip: [], lineEnds: ["is"], tabs: [], breaks: [], spaces: [])
    static let slide = XMLTextRules(text: ["t"], skip: ["pPr", "rPr", "endParaRPr", "Fallback"], lineEnds: ["p"], tabs: [],
                                    breaks: ["br"], spaces: [])
    static let openDocument = XMLTextRules(text: ["p", "h"], skip: ["tracked-changes", "annotation"], lineEnds: ["p", "h"],
                                           tabs: ["tab"], breaks: ["line-break"], spaces: ["s"])
}

/// SAX collector over untrusted XML. Documents that declare a DTD are refused before
/// parsing, external entities are never resolved, and parsing stops at the character cap.
final class XMLTextCollector: NSObject, XMLParserDelegate {
    let rules: XMLTextRules
    let maxCharacters: Int
    private(set) var text = ""
    private(set) var reachedLimit = false
    private var count = 0
    private var textDepth = 0
    private var skipDepth = 0

    init(rules: XMLTextRules, maxCharacters: Int) {
        self.rules = rules
        self.maxCharacters = maxCharacters
    }

    static func collect(_ data: Data, rules: XMLTextRules, maxCharacters: Int) -> (text: String, reachedLimit: Bool)? {
        guard data.range(of: Data("<!DOCTYPE".utf8)) == nil, data.range(of: Data("<!ENTITY".utf8)) == nil else { return nil }
        let collector = XMLTextCollector(rules: rules, maxCharacters: maxCharacters)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        parser.delegate = collector
        _ = parser.parse()
        return (collector.text, collector.reachedLimit)
    }

    static func localName(_ name: String) -> Substring {
        guard let colon = name.lastIndex(of: ":") else { return Substring(name) }
        return name[name.index(after: colon)...]
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        let name = String(Self.localName(elementName))
        if skipDepth > 0 || rules.skip.contains(name) {
            skipDepth += 1
            return
        }
        if rules.text.contains(name) { textDepth += 1 }
        if rules.tabs.contains(name) {
            append("\t", parser)
        } else if rules.breaks.contains(name) {
            append("\n", parser)
        } else if rules.spaces.contains(name) {
            append(" ", parser)
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if skipDepth > 0 {
            skipDepth -= 1
            return
        }
        let name = String(Self.localName(elementName))
        if rules.text.contains(name) { textDepth = max(0, textDepth - 1) }
        if rules.lineEnds.contains(name), !text.isEmpty, text.last != "\n" { append("\n", parser) }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard skipDepth == 0, textDepth > 0 else { return }
        append(string, parser)
    }

    private func append(_ piece: String, _ parser: XMLParser) {
        guard !reachedLimit else { return }
        let length = piece.count
        if count + length < maxCharacters {
            text += piece
            count += length
        } else {
            text += piece.prefix(maxCharacters - count)
            count = maxCharacters
            reachedLimit = true
            parser.abortParsing()
        }
    }
}
