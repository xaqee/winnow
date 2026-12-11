import ContentExtraction
import Domain
import FileAccess
import Foundation

/// Assigns overlapping virtual categories with visible evidence. Categories are labels:
/// they never move, rename, tag or select a file for removal.
///
/// The baseline classifier is a transparent, versioned policy over file type, macOS
/// metadata, names and (when content analysis is on) bounded document text, Office and
/// OpenDocument text, text recognized in pictures, scans and iWork previews, and image
/// headers. Evidence names where the text came from, and recognized text never yields more
/// than a Likely band. A trained Core ML text model can replace `ReceiptTextModel` behind the
/// same interface once a licensed, evaluated corpus exists.
public struct Categorizer: Sendable {
    public enum Mode: Sendable { case metadataOnly, contentAware }

    public static let revision = "categories-rules-2"

    /// Plain documents and PDFs, read only up to `maxTextDocumentSize`.
    static let plainDocumentExtensions: Set<String> = ["pdf", "txt", "rtf", "md"]
    /// Documents whose name and text can make them a receipt.
    static let documentExtensions = plainDocumentExtensions.union(OfficeTextExtractor.extensions).union(OfficeTextExtractor.previewExtensions)
    static let maxPages = 3
    static let maxCharacters = 8_000
    static let maxTextDocumentSize: Int64 = 60_000_000
    /// Office and iWork containers: only the ZIP index and a few parts are inflated.
    static let maxContainerSize: Int64 = 100_000_000
    /// Text recognition limits for pictures; see `recognizesText(in:facts:)`.
    static let maxCandidatePictureSize: Int64 = 50_000_000
    static let maxOtherPictureSize: Int64 = 20_000_000
    static let minPictureSide = 300

    public let mode: Mode

    public init(mode: Mode) {
        self.mode = mode
    }

    /// Whether `classify` reads this file's contents in content-aware mode: every picture's
    /// header (and possibly its text), and documents within their size cap.
    public func wantsContent(_ file: FileRecord) -> Bool {
        guard mode == .contentAware, !file.isCloudBacked, !file.snapshot.isDataless else { return false }
        if ImageAnalyzer.imageExtensions.contains(file.fileExtension) { return true }
        return Self.documentSizeCap(file.fileExtension).map { file.size <= $0 } ?? false
    }

    static func documentSizeCap(_ ext: String) -> Int64? {
        if plainDocumentExtensions.contains(ext) { return maxTextDocumentSize }
        if OfficeTextExtractor.extensions.contains(ext) || OfficeTextExtractor.previewExtensions.contains(ext) { return maxContainerSize }
        return nil
    }

    /// Text recognition uses `TextRecognizer.Options` defaults: the `.fast` level without
    /// language correction, at most 2,000 pixels and 3 PDF pages. `cancel` stops it between
    /// pages and while Vision reports progress.
    public func classify(_ file: FileRecord, cancel: CancellationFlag? = nil) -> [CategoryPrediction] {
        guard wantsContent(file) else { return classify(file, text: nil, image: nil) }
        let recognition = TextRecognizer.Options(maxPages: Self.maxPages, cancel: cancel)
        if ImageAnalyzer.imageExtensions.contains(file.fileExtension) {
            let image = ImageAnalyzer.facts(path: file.path)
            let text = Self.recognizesText(in: file, facts: image)
                ? TextExtractor.extract(path: file.path, maxCharacters: Self.maxCharacters, maxFileSize: Self.maxCandidatePictureSize,
                                        recognition: recognition)
                : nil
            return classify(file, text: text, image: image)
        }
        let text = TextExtractor.extract(path: file.path, maxPages: Self.maxPages, maxCharacters: Self.maxCharacters,
                                         maxFileSize: Self.documentSizeCap(file.fileExtension) ?? 0, recognition: recognition)
        return classify(file, text: text, image: nil)
    }

    /// Text recognition is limited to pictures that plausibly show a document, which bounds
    /// its cost on large photo folders:
    /// - screenshots, and pictures named like a scan or a receipt, up to 50 MB;
    /// - other pictures up to 20 MB whose shorter side is at least 300 pixels, unless they
    ///   carry a camera model. Camera photos are not read, so a photographed receipt is found
    ///   only by its name.
    /// Undecodable pictures and pictures above 50 megapixels are never recognized.
    static func recognizesText(in file: FileRecord, facts: ImageFacts?) -> Bool {
        guard let facts, facts.width > 0, facts.height > 0, file.size <= maxCandidatePictureSize else { return false }
        let stem = (file.name as NSString).deletingPathExtension
        if isScreenshot(file, stem: stem) || Names.scan.matches(stem) || !receiptNameHits(stem).isEmpty { return true }
        return facts.cameraModel == nil && file.size <= maxOtherPictureSize && min(facts.width, facts.height) >= minPictureSide
    }

    static func isScreenshot(_ file: FileRecord, stem: String) -> Bool {
        ExtendedAttributes.has(ExtendedAttributes.screenCapture, path: file.path) || Names.screenshot.matches(stem)
    }

    static func receiptNameHits(_ stem: String) -> [String] {
        let lower = stem.lowercased()
        return ReceiptTextModel.nameTerms.filter { lower.contains($0) }.sorted()
    }

    public func classify(_ file: FileRecord, text: ExtractedText?, image: ImageFacts?) -> [CategoryPrediction] {
        let ext = file.fileExtension
        let stem = (file.name as NSString).deletingPathExtension
        var out: [CategoryPrediction] = []
        func add(_ category: CategoryID, _ band: ScoreBand, _ evidence: String, _ kind: EvidenceKind, from source: ExtractedText? = nil) {
            out.append(CategoryPrediction(file: file, category: category, band: band, evidence: evidence, evidenceKind: kind,
                                          modelRevision: source.map { Self.revision + "+" + $0.revision } ?? Self.revision,
                                          coverage: source?.coverageDescription))
        }
        let readable = text.flatMap { text in
            (text.hasTextLayer || text.source.isRecognized) && !text.text.isEmpty ? text : nil
        }

        if let kind = FileTypes.installers[ext] { add(.installers, .certain, kind, .fileType) }
        if let kind = FileTypes.archives[ext] { add(.archives, .certain, kind, .fileType) }
        if let kind = FileTypes.workDocuments[ext] { add(.workDocuments, .certain, kind, .fileType) }

        if VideoAnalyzer.videoExtensions.contains(ext) || ext == "avi" || ext == "mkv" || ext == "webm" {
            if Names.screenRecording.matches(stem) {
                add(.videos, .certain, String(localized: "Video file named like a screen recording"), .fileType)
            } else {
                add(.videos, .certain, String(localized: "\(ext.uppercased()) video"), .fileType)
            }
        }

        if ImageAnalyzer.imageExtensions.contains(ext) {
            if ExtendedAttributes.has(ExtendedAttributes.screenCapture, path: file.path) {
                add(.screenshots, .strong, "macOS marked this as a screen capture", .systemMetadata)
            } else if Names.screenshot.matches(stem) {
                add(.screenshots, .likely, String(localized: "Named like a screenshot"), .fileName)
            }
            if let image, let model = image.cameraModel {
                add(.photos, .strong, String(localized: "Taken with \(model)"), .imageMetadata)
            } else if image == nil, Names.cameraPhoto.matches(stem) {
                add(.photos, .likely, String(localized: "Named like a camera photo"), .fileName)
            }
            if Names.scan.matches(stem) {
                add(.scans, .likely, String(localized: "Named like a scan"), .fileName)
            }
            if let readable, let receipt = Self.receipt(from: readable, nameHits: Self.receiptNameHits(stem), isPicture: true) {
                add(.receipts, receipt.band, receipt.evidence, .contents, from: readable)
            }
        }

        if Self.documentExtensions.contains(ext) {
            let nameHits = Self.receiptNameHits(stem)
            if let readable {
                if let receipt = Self.receipt(from: readable, nameHits: nameHits, isPicture: false) {
                    add(.receipts, receipt.band, receipt.evidence, .contents, from: readable)
                }
            } else if !nameHits.isEmpty {
                add(.receipts, mode == .metadataOnly ? .likely : .possible, String(localized: "File name contains “\(nameHits[0])”"), .fileName)
            }
            if ext == "pdf", let text, !text.hasTextLayer, text.totalPages > 0 {
                add(.scans, .strong, String(localized: "PDF pages are images with no text layer"), .contents, from: text)
            } else if ext == "pdf", Names.scan.matches(stem) {
                add(.scans, .likely, String(localized: "Named like a scan"), .fileName)
            }
        }
        return out
    }

    /// Receipt evidence from text, naming where the text came from. Recognized text can
    /// contain recognition errors, so it never yields more than Likely.
    static func receipt(from text: ExtractedText, nameHits: [String], isPicture: Bool) -> (band: ScoreBand, evidence: String)? {
        let result = ReceiptTextModel.score(text.text)
        let languageNote = text.language.flatMap { Locale.current.localizedString(forLanguageCode: $0) }.map { " · \($0)" } ?? ""
        let quoted = result.terms.prefix(3).map { "“\($0)”" }.joined(separator: ", ")
        let mentions = quoted.isEmpty ? "mentions an amount" : "mentions \(quoted)"
        let subject = textSubject(text.source, isPicture: isPicture)
        let score = result.score + (nameHits.isEmpty ? 0 : 1.5)
        var band: ScoreBand
        let evidence: String
        if result.hasStrongTerm, score >= 4 {
            band = score >= 7 ? .strong : .likely
            evidence = (subject.map { String(localized: "\($0) \(mentions)") } ?? mentions.prefix(1).uppercased() + mentions.dropFirst()) + languageNote
        } else if score >= 3, let name = nameHits.first {
            band = .possible
            evidence = String(localized: "Named “\(name)”") + (subject.map { ", and \($0.prefix(1).lowercased() + $0.dropFirst()) \(mentions)" } ?? " and \(mentions)")
        } else {
            return nil
        }
        if text.source.isRecognized { band = min(band, .likely) }
        return (band, evidence)
    }

    /// Where the text came from, as the subject of an evidence sentence; nil for text stored in the file.
    static func textSubject(_ source: TextSource, isPicture: Bool) -> String? {
        switch source {
        case .textLayer: nil
        case .documentXML: String(localized: "Document text")
        case .textRecognition: isPicture ? String(localized: "Text recognized in the picture") : String(localized: "Text recognized in the scanned pages")
        case .previewRecognition: String(localized: "Text recognized in the document preview")
        }
    }
}

enum FileTypes {
    static let installers: [String: String] = [
        "dmg": String(localized: "Disk image"), "pkg": String(localized: "Installer package"), "mpkg": String(localized: "Installer package"), "xip": String(localized: "Signed archive (Xcode)"),
        "iso": String(localized: "Disk image"),
    ]
    static let archives: [String: String] = [
        "zip": String(localized: "ZIP archive"), "rar": String(localized: "RAR archive"), "7z": "7-Zip archive", "tar": String(localized: "Tar archive"), "gz": String(localized: "Gzip archive"),
        "tgz": String(localized: "Gzip archive"), "bz2": String(localized: "Bzip2 archive"), "xz": String(localized: "XZ archive"), "zst": String(localized: "Zstandard archive"),
    ]
    static let workDocuments: [String: String] = [
        "docx": String(localized: "Word document"), "doc": String(localized: "Word document"), "pages": String(localized: "Pages document"), "key": String(localized: "Keynote presentation"),
        "pptx": String(localized: "PowerPoint presentation"), "ppt": String(localized: "PowerPoint presentation"), "xlsx": String(localized: "Excel spreadsheet"),
        "xls": String(localized: "Excel spreadsheet"), "numbers": String(localized: "Numbers spreadsheet"), "odt": String(localized: "OpenDocument text"),
        "ods": String(localized: "OpenDocument spreadsheet"), "odp": String(localized: "OpenDocument presentation"),
    ]
}

struct NamePattern: @unchecked Sendable {
    let regex: NSRegularExpression

    init(_ pattern: String) {
        regex = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    func matches(_ value: String) -> Bool {
        regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
    }
}

enum Names {
    static let screenshot = NamePattern(#"^(screenshot|screen shot|bildschirmfoto|capture d.écran|schermafbeelding|captura de pantalla|cleanshot|スクリーンショット|截屏|屏幕快照)"#)
    static let screenRecording = NamePattern(#"^(screen recording|bildschirmaufnahme|enregistrement de l.écran|cleanshot)"#)
    static let cameraPhoto = NamePattern(#"^(img|dsc|dscn|dscf|pxl|_dsc|gopr|dji)[_-]?\d{3,}"#)
    static let scan = NamePattern(#"(^|[\s_-])(scan|scanned|scansione|escaneo)([\s_-]|\d|$)"#)
}

/// Weighted multilingual term evidence for invoices and receipts. Scores map to coarse
/// bands; they are not calibrated probabilities.
enum ReceiptTextModel {
    static let nameTerms = ["invoice", "receipt", "rechnung", "factura", "facture", "quittung", "fattura", "bill", "order"]

    static let strongTerms: [String: Double] = [
        "invoice": 3, "receipt": 3, "tax invoice": 3, "amount due": 3, "bill to": 2.5, "invoice number": 3,
        "order number": 2, "rechnung": 3, "factura": 3, "facture": 3, "quittung": 3, "reçu": 2.5, "recibo": 3,
        "fattura": 3, "subtotal": 2, "total due": 2.5, "vat": 1.5, "gst": 1.5, "payment received": 2.5,
    ]
    static let weakTerms: [String: Double] = [
        "total": 1, "payment": 1, "paid": 1, "due date": 1, "qty": 1, "quantity": 0.75, "unit price": 1, "tax": 0.75,
        "billing": 1, "card ending": 1.5, "transaction": 0.75, "order": 0.5, "summe": 1, "betrag": 1, "importe": 1,
    ]

    static let currency = try! NSRegularExpression(pattern: #"([$€£₹¥]\s?\d)|(\d[.,]\d{2}\s?(usd|eur|gbp|inr|aud|cad|jpy|chf))"#, options: [.caseInsensitive])

    struct Result {
        let score: Double
        let terms: [String]
        let hasStrongTerm: Bool
    }

    static func score(_ text: String) -> Result {
        let lower = text.lowercased()
        var score = 0.0
        var hits: [(String, Double)] = []
        var strong = false
        for (term, weight) in strongTerms where contains(lower, term) {
            score += weight
            hits.append((term, weight))
            strong = true
        }
        for (term, weight) in weakTerms where contains(lower, term) {
            score += weight
            hits.append((term, weight))
        }
        let range = NSRange(lower.startIndex..., in: lower)
        let currencyHits = min(2, currency.numberOfMatches(in: lower, range: range))
        if currencyHits > 0 {
            score += Double(currencyHits)
        }
        let terms = hits.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.map(\.0)
        return Result(score: score, terms: terms, hasStrongTerm: strong)
    }

    /// Whole-word containment so "tax" does not match "syntax".
    static func contains(_ text: String, _ term: String) -> Bool {
        var search = text.startIndex..<text.endIndex
        while let found = text.range(of: term, range: search) {
            let before = found.lowerBound == text.startIndex ? nil : text[text.index(before: found.lowerBound)]
            let after = found.upperBound == text.endIndex ? nil : text[found.upperBound]
            if !(before?.isLetter ?? false), !(after?.isLetter ?? false) { return true }
            search = found.upperBound..<text.endIndex
        }
        return false
    }
}
