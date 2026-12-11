import CoreGraphics
import Domain
import Foundation
import ImageIO
import PDFKit
import Vision

/// On-device text recognition (OCR) with Vision for pictures, PDF pages without a text
/// layer, and document previews. Nothing leaves the device, and recognized text stays in
/// memory only. Recognized text can contain errors and is untrusted data: it is evidence
/// for a label, never a reason to remove a file.
///
/// Bounded: pictures are downsampled through ImageIO before decoding, PDFs are rendered for
/// a few pages at a capped size, sources with too many pixels are not decoded, and output is
/// capped by the caller's character budget.
public enum TextRecognizer {
    /// Pipeline revision (rendering, bounds, line ordering). `revision(for:)` adds the Vision
    /// request revision and recognition settings actually used.
    public static let revision = "vision-ocr-1"

    public enum Level: String, Sendable {
        case fast, accurate
    }

    /// How to recognize text, independent of how much text the caller wants.
    ///
    /// The defaults are chosen for whole-folder categorization. `.fast` is several times cheaper
    /// per page than `.accurate` and reads printed text in screenshots, scans and receipts
    /// well; `.accurate` is better at handwriting and small print but its cost (and its
    /// first-use model load) does not fit a background pass over many files. Language
    /// correction is off so amounts, dates and identifiers stay verbatim rather than being
    /// "corrected" toward dictionary words.
    public struct Options: Sendable {
        /// Longest side, in pixels, of the image handed to Vision.
        public var maxPixelDimension: Int
        /// PDF pages rendered and recognized at most.
        public var maxPages: Int
        /// Pictures with more source pixels than this are not decoded at all.
        public var maxSourcePixels: Int
        public var level: Level
        public var usesLanguageCorrection: Bool
        /// Checked between pages and while Vision reports progress.
        public var cancel: CancellationFlag?

        public init(maxPixelDimension: Int = 2000, maxPages: Int = 3, maxSourcePixels: Int = 50_000_000, level: Level = .fast,
                    usesLanguageCorrection: Bool = false, cancel: CancellationFlag? = nil) {
            self.maxPixelDimension = maxPixelDimension
            self.maxPages = maxPages
            self.maxSourcePixels = maxSourcePixels
            self.level = level
            self.usesLanguageCorrection = usesLanguageCorrection
            self.cancel = cancel
        }
    }

    /// The revision recorded with evidence from one recognition setting.
    public static func revision(for options: Options) -> String {
        "\(revision)-r3-\(options.level.rawValue)" + (options.usesLanguageCorrection ? "-corrected" : "")
    }

    /// Text recognized in a picture file. Cloud placeholders and files over `maxFileSize`
    /// are never opened.
    public static func recognizeImage(path: String, maxCharacters: Int = 20_000, maxFileSize: Int64 = 100_000_000,
                                      options: Options = Options()) -> ExtractedText? {
        guard TextExtractor.readableFile(path, maxFileSize: maxFileSize) != nil,
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let result = recognize(source, maxCharacters: maxCharacters, options: options)
        else { return nil }
        var coverage = result.scaled
            ? String(localized: "Picture scaled to \(options.maxPixelDimension.formatted()) pixels and read by text recognition")
            : String(localized: "Picture read by text recognition")
        if result.truncated { coverage += ", first \(result.text.count.formatted()) characters kept" }
        return ExtractedText(text: result.text, truncated: result.truncated, hasTextLayer: false,
                             language: TextExtractor.language(of: result.text), source: .textRecognition,
                             revision: revision(for: options), coverage: coverage)
    }

    /// Text recognized on the first pages of a PDF, whatever its text layer holds.
    public static func recognizePDF(path: String, maxCharacters: Int = 20_000, maxFileSize: Int64 = 200_000_000,
                                    options: Options = Options()) -> ExtractedText? {
        guard TextExtractor.readableFile(path, maxFileSize: maxFileSize) != nil,
              let document = PDFDocument(url: URL(fileURLWithPath: path)), !document.isLocked else { return nil }
        return recognizePages(of: document, maxPages: options.maxPages, maxCharacters: maxCharacters, options: options)
    }

    static func recognizePages(of document: PDFDocument, maxPages: Int, maxCharacters: Int, options: Options) -> ExtractedText? {
        guard let pages = recognizedPages(of: document, maxPages: maxPages, maxCharacters: maxCharacters, options: options) else { return nil }
        let (read, total) = (pages.pagesRead, pages.totalPages)
        var coverage = read == total
            ? String(localized: "All \(total) page\(total == 1 ? "" : "s") read by text recognition")
            : String(localized: "First \(read) of \(total) pages read by text recognition")
        if pages.truncated { coverage += ", first \(pages.text.count.formatted()) characters kept" }
        return ExtractedText(text: pages.text, pagesRead: read, totalPages: total, truncated: pages.truncated || read < total,
                             hasTextLayer: false, language: TextExtractor.language(of: pages.text), source: .textRecognition,
                             revision: TextExtractor.revision + "+" + revision(for: options), coverage: coverage)
    }

    struct Recognition {
        let text: String
        /// The character cap cut the recognized text short.
        let truncated: Bool
        let scaled: Bool
        var pagesRead = 0
        var totalPages = 0
    }

    /// Renders and recognizes the first pages in order. Stops at the first page that cannot be
    /// rendered or recognized, so "first N pages" stays true; nil when no page was read.
    static func recognizedPages(of document: PDFDocument, maxPages: Int, maxCharacters: Int, options: Options) -> Recognition? {
        let total = document.pageCount
        var text = ""
        var read = 0
        var truncated = false
        for index in 0..<min(total, max(0, min(maxPages, options.maxPages))) {
            guard options.cancel?.isCancelled != true,
                  let lines = autoreleasepool(invoking: { () -> [String]? in
                      guard let page = document.page(at: index), let image = render(page, maxPixel: options.maxPixelDimension) else { return nil }
                      return recognizeLines(in: image, options: options)
                  }) else { break }
            text += lines.joined(separator: "\n") + "\n"
            read += 1
            if text.count >= maxCharacters {
                truncated = true
                text = String(text.prefix(maxCharacters))
                break
            }
        }
        guard read > 0 else { return nil }
        return Recognition(text: text.trimmingCharacters(in: .whitespacesAndNewlines), truncated: truncated, scaled: false,
                           pagesRead: read, totalPages: total)
    }

    /// Downsamples through ImageIO (orientation applied) and recognizes the result.
    static func recognize(_ source: CGImageSource, maxCharacters: Int, options: Options) -> Recognition? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= options.maxSourcePixels / height
        else { return nil }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: options.maxPixelDimension,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary),
              let lines = recognizeLines(in: image, options: options) else { return nil }
        let full = lines.joined(separator: "\n")
        let text = String(full.prefix(maxCharacters))
        return Recognition(text: text, truncated: text.count < full.count, scaled: max(width, height) > options.maxPixelDimension)
    }

    /// Recognized text in reading order: one string per visual row, rows top to bottom.
    /// Returns nil when Vision fails or the work was cancelled.
    public static func recognizeLines(in image: CGImage, options: Options = Options()) -> [String]? {
        guard options.cancel?.isCancelled != true else { return nil }
        let request = VNRecognizeTextRequest()
        request.revision = VNRecognizeTextRequestRevision3
        request.recognitionLevel = options.level == .accurate ? .accurate : .fast
        request.usesLanguageCorrection = options.usesLanguageCorrection
        if let cancel = options.cancel {
            request.progressHandler = { request, _, _ in
                if cancel.isCancelled { request.cancel() }
            }
        }
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            return nil
        }
        guard options.cancel?.isCancelled != true else { return nil }
        let pieces = (request.results ?? []).compactMap { observation -> (String, CGRect)? in
            guard let candidate = observation.topCandidates(1).first, !candidate.string.isEmpty else { return nil }
            return (candidate.string, observation.boundingBox)
        }
        return readingOrder(pieces)
    }

    /// Groups observations into rows (Vision's origin is bottom-left) and orders each row
    /// left to right, so a label and its amount stay on one line.
    static func readingOrder(_ pieces: [(String, CGRect)]) -> [String] {
        var rows: [[(String, CGRect)]] = []
        for piece in pieces.sorted(by: { $0.1.midY > $1.1.midY }) {
            if let anchor = rows.last?.first, abs(anchor.1.midY - piece.1.midY) < min(anchor.1.height, piece.1.height) / 2 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { $0.sorted { $0.1.minX < $1.1.minX }.map(\.0).joined(separator: " ") }
    }

    /// Renders one PDF page to an opaque grayscale bitmap whose longest side is at most
    /// `maxPixel`, and never above 300 dpi.
    static func render(_ page: PDFPage, maxPixel: Int) -> CGImage? {
        let box = page.bounds(for: .cropBox)
        let quarterTurns = ((page.rotation % 360) + 360) % 360 / 90
        let size = quarterTurns % 2 == 1 ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1, maxPixel > 0 else { return nil }
        let scale = min(CGFloat(maxPixel) / max(size.width, size.height), 300 / 72)
        let width = max(1, Int((size.width * scale).rounded(.down)))
        let height = max(1, Int((size.height * scale).rounded(.down)))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context)
        return context.makeImage()
    }
}
