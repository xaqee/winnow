import ContentExtraction
import Domain
import FileAccess
import Foundation
import Testing
@testable import Categorization

/// Vision text recognition can be missing on a build host; those tests are skipped there. The probe runs once, off
/// Swift's shared thread pool (see `offPool`).
enum OCRProbe {
    private static let probe = Task {
        await offPool {
            let lines = TextRecognizer.recognizeLines(in: RenderedText.image(["Probe 4471"])) ?? []
            return lines.joined(separator: " ").contains("4471")
        }
    }
    static var available: Bool { get async { await probe.value } }
    static let unavailable: Comment = "Vision text recognition is not available on this Mac"
}

extension ZipError {
    var isMalformed: Bool {
        if case .malformed = self { return true }
        return false
    }

    var isUnsupported: Bool {
        if case .unsupported = self { return true }
        return false
    }
}

/// The `ZipError` a body throws, or nil when it succeeds or throws something else.
func zipError(_ body: () throws -> Any) -> ZipError? {
    do {
        _ = try body()
        return nil
    } catch {
        return error as? ZipError
    }
}

func fakeRecord(_ name: String, size: Int64, cloud: Bool = false, flags: UInt32 = 0) -> FileRecord {
    let snapshot = FileSnapshot(identity: FileIdentity(device: 1, inode: 1), kind: .file, logicalSize: size, allocatedSize: size,
                                modified: Date(), created: nil, linkCount: 1, flags: flags)
    return FileRecord(path: "/nonexistent/" + name, snapshot: snapshot, rootPath: "/nonexistent", volumeName: "Test", isCloudBacked: cloud)
}

@Suite("ZIP reader")
struct ZipReaderTests {
    func open(_ data: Data, in fx: Fixture, as name: String = "test.zip", limits: ZipArchive.Limits = .init()) throws -> ZipArchive {
        try ZipArchive(path: fx.write(name, data), limits: limits)
    }

    @Test func readsStoredAndDeflatedEntries() throws {
        let fx = try Fixture()
        let text = String(repeating: "Total due 144.00 EUR. ", count: 400)
        var zip = ZipWriter()
        zip.add("parts/deflated.xml", text)
        zip.add("stored.txt", "plain stored bytes", deflate: false)
        zip.add(ZipWriter.Item(name: "empty", data: Data(), deflate: false))
        let archive = try open(zip.build(), in: fx)
        #expect(archive.entries.map(\.name) == ["parts/deflated.xml", "stored.txt", "empty"])
        let deflated = try #require(archive.entry(named: "parts/deflated.xml"))
        let stored = try #require(archive.entry(named: "stored.txt"))
        let empty = try #require(archive.entry(named: "empty"))
        #expect(deflated.compressedSize < deflated.uncompressedSize)
        #expect(try archive.contents(of: deflated) == Data(text.utf8))
        #expect(try archive.contents(of: deflated, prefix: 100) == Data(text.utf8).prefix(100))
        #expect(try archive.contents(of: stored) == Data("plain stored bytes".utf8))
        #expect(try archive.contents(of: empty).isEmpty)
        #expect(archive.entry(named: "missing") == nil)
        #expect(archive.bytesInflated == text.utf8.count + 100 + 18)
    }

    @Test func malformedContainersAreRefused() throws {
        let fx = try Fixture()
        let valid = OfficeFixtures.docx(paragraphs: ["Hello"])
        var outOfRange = valid
        outOfRange.setLE(0x7FFF_0000, 4, at: valid.endRecordOffset + 16)
        var oversizedDirectory = valid
        oversizedDirectory.setLE(UInt32(valid.count), 4, at: valid.endRecordOffset + 12)
        var extraEntries = valid
        extraEntries.setLE(9, 2, at: valid.endRecordOffset + 8)
        extraEntries.setLE(9, 2, at: valid.endRecordOffset + 10)
        let cases: [String: Data] = [
            "empty": Data(),
            "short": Data([0x50, 0x4B, 0x05, 0x06]),
            "random": randomData(5000, seed: 3),
            "truncated": valid.prefix(valid.count - 10),
            "prefixed": randomData(100, seed: 4) + valid,
            "directory out of range": outOfRange,
            "directory overlaps end record": oversizedDirectory,
            "more entries than records": extraEntries,
        ]
        for (name, data) in cases {
            #expect(throws: (any Error).self, "\(name)") { try open(data, in: fx, as: name + ".docx") }
            #expect(OfficeTextExtractor.extract(path: fx.path(name + ".docx")) == nil, "\(name)")
        }
    }

    @Test func entryDamageIsCaughtOnRead() throws {
        let fx = try Fixture()
        var zip = ZipWriter()
        zip.add(ZipWriter.Item(name: "bad-crc.xml", data: Data("<a>hello</a>".utf8), crc: 0x1234_5678))
        zip.add(ZipWriter.Item(name: "bzip2.bin", data: Data("payload".utf8), deflate: false, method: 12))
        zip.add(ZipWriter.Item(name: "stored-mismatch", data: Data("abc".utf8), deflate: false, declaredSize: 2))
        zip.add(ZipWriter.Item(name: "not-deflate", data: Data(repeating: 0xFF, count: 64), deflate: false, method: 8))
        let archive = try open(zip.build(), in: fx)
        let badCRC = try #require(archive.entry(named: "bad-crc.xml"))
        #expect(zipError { try archive.contents(of: badCRC) }?.isMalformed == true)
        #expect(try archive.contents(of: badCRC, prefix: 3) == Data("<a>".utf8), "a prefix cannot be checksummed")
        let bzip = try #require(archive.entry(named: "bzip2.bin"))
        #expect(zipError { try archive.contents(of: bzip) }?.isUnsupported == true)
        let mismatch = try #require(archive.entry(named: "stored-mismatch"))
        #expect(zipError { try archive.contents(of: mismatch) }?.isMalformed == true)
        let garbage = try #require(archive.entry(named: "not-deflate"))
        #expect(zipError { try archive.contents(of: garbage) }?.isMalformed == true)

        var shifted = zip.build()
        shifted.setLE(0, 4, at: 0)
        let damaged = try open(shifted, in: fx, as: "damaged.zip")
        let first = try #require(damaged.entries.first)
        #expect(zipError { try damaged.contents(of: first) }?.isMalformed == true)
    }

    @Test func encryptedEntriesAreNotRead() throws {
        let fx = try Fixture()
        var zip = ZipWriter()
        zip.add(ZipWriter.Item(name: "word/document.xml", data: Data("<w:t>secret</w:t>".utf8), flags: 0x1))
        let archive = try open(zip.build(), in: fx, as: "locked.docx")
        let entry = try #require(archive.entries.first)
        #expect(entry.isEncrypted)
        #expect(throws: ZipError.encrypted) { try archive.contents(of: entry) }
        #expect(OfficeTextExtractor.extract(path: fx.path("locked.docx")) == nil)
        // Password-protected Office files are not ZIP at all (compound file binary).
        try fx.write("protected.docx", Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + randomData(2000, seed: 5))
        #expect(TextExtractor.extract(path: fx.path("protected.docx")) == nil)
    }

    @Test func zip64AndDuplicateNamesAreRefused() throws {
        let fx = try Fixture()
        var many = OfficeFixtures.docx(paragraphs: ["Hello"])
        many.setLE(0xFFFF, 2, at: many.endRecordOffset + 8)
        many.setLE(0xFFFF, 2, at: many.endRecordOffset + 10)
        #expect(zipError { try open(many, in: fx, as: "zip64.zip") }?.isUnsupported == true)

        var huge = ZipWriter()
        huge.add(ZipWriter.Item(name: "big", data: Data("x".utf8), deflate: false, declaredSize: 0xFFFF_FFFF))
        #expect(zipError { try open(huge.build(), in: fx, as: "zip64-entry.zip") }?.isUnsupported == true)

        var twins = ZipWriter()
        twins.add("word/document.xml", "<a>one</a>")
        twins.add("word/document.xml", "<a>two</a>")
        #expect(zipError { try open(twins.build(), in: fx, as: "twins.zip") }?.isMalformed == true)
    }

    @Test func limitsStopZipBombs() throws {
        let fx = try Fixture()
        var crowded = ZipWriter()
        for index in 0..<4 { crowded.add("part\(index).xml", "<a/>") }
        #expect(throws: ZipError.tooManyEntries) { try open(crowded.build(), in: fx, as: "crowded.zip", limits: .init(maxEntries: 3)) }

        // 4 MB of zeros deflates to a few kilobytes. Never read whole, so no checksum is needed.
        var bomb = ZipWriter()
        bomb.add(ZipWriter.Item(name: "word/document.xml", data: Data(count: 4 << 20), crc: 0))
        let bombArchive = try open(bomb.build(), in: fx, as: "bomb.docx", limits: .init(maxEntrySize: 1 << 20))
        let bombEntry = try #require(bombArchive.entries.first)
        #expect(bombEntry.compressedSize < 64 * 1024)
        #expect(throws: ZipError.entryTooLarge) { try bombArchive.contents(of: bombEntry) }
        #expect(throws: ZipError.entryTooLarge) { try bombArchive.contents(of: bombEntry, prefix: 10) }
        #expect(OfficeTextExtractor.extract(path: fx.path("bomb.docx"), limits: .init(maxEntrySize: 1 << 20)) == nil)

        // A header that understates the size is caught as soon as output passes it.
        var liar = ZipWriter()
        liar.add(ZipWriter.Item(name: "word/document.xml", data: Data(count: 1 << 20), declaredSize: 1000, crc: 0))
        let liarArchive = try open(liar.build(), in: fx, as: "liar.docx")
        let liarEntry = try #require(liarArchive.entries.first)
        #expect(zipError { try liarArchive.contents(of: liarEntry) }?.isMalformed == true)
        #expect(liarArchive.bytesInflated == 0)

        var heavy = ZipWriter()
        heavy.add(ZipWriter.Item(name: "a.bin", data: randomData(64 << 10, seed: 6), deflate: false))
        heavy.add(ZipWriter.Item(name: "b.bin", data: randomData(64 << 10, seed: 7), deflate: false))
        let heavyArchive = try open(heavy.build(), in: fx, as: "heavy.zip", limits: .init(maxTotalSize: 96 << 10))
        _ = try heavyArchive.contents(of: heavyArchive.entries[0])
        #expect(throws: ZipError.totalSizeExceeded) { try heavyArchive.contents(of: heavyArchive.entries[1]) }
        #expect(try heavyArchive.contents(of: heavyArchive.entries[1], prefix: 1000).count == 1000)
    }

    @Test func corruptedContainersNeverCrash() throws {
        let fx = try Fixture()
        let valid = OfficeFixtures.docx(paragraphs: OfficeFixtures.invoiceParagraphs)
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next(_ bound: Int) -> Int {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Int(state % UInt64(max(1, bound)))
        }
        for round in 0..<300 {
            var data = valid
            switch round % 3 {
            case 0:
                for _ in 0...next(8) { data[next(data.count)] = UInt8(next(256)) }
            case 1:
                data = data.prefix(next(data.count))
            default:
                let tail = min(160, data.count)
                for _ in 0...next(4) { data[data.count - tail + next(tail)] = UInt8(next(256)) }
            }
            let path = try fx.write("fuzz-\(round).docx", data)
            if let archive = try? ZipArchive(path: path) {
                for entry in archive.entries { _ = try? archive.contents(of: entry) }
            }
            _ = TextExtractor.extract(path: path)
        }
    }
}

@Suite("Office and iWork text")
struct OfficeTextTests {
    @Test func wordBodyTextSkipsDeletionsPropertiesAndFallbacks() throws {
        let fx = try Fixture()
        let extra = #"<w:p><w:pPr><w:tabs><w:tab w:val="left" w:pos="720"/></w:tabs></w:pPr><w:r><w:t>Terms</w:t></w:r></w:p>"#
            + "<w:p><w:del><w:r><w:delText>Old total $999.00</w:delText></w:r></w:del></w:p>"
            + "<w:p><w:r><w:t>Qty</w:t></w:r><w:r><w:tab/><w:t>2</w:t></w:r></w:p>"
            + #"<w:p><mc:AlternateContent xmlns:mc="mc"><mc:Choice><w:r><w:t>Shape text</w:t></w:r></mc:Choice>"#
            + "<mc:Fallback><w:r><w:t>Shape text</w:t></w:r></mc:Fallback></mc:AlternateContent></w:p>"
        let path = try fx.write("letter.docx", OfficeFixtures.docx(paragraphs: OfficeFixtures.invoiceParagraphs, extraBody: extra))
        let text = try #require(TextExtractor.extract(path: path))
        #expect(text.source == .documentXML)
        #expect(text.hasTextLayer)
        #expect(text.text.hasPrefix("INVOICE\nInvoice number 4471\nBill to: Example Ltd\nSubtotal $120.00\nTotal due $144.00\nTerms\nQty\t2"))
        #expect(!text.text.contains("999"))
        #expect(text.text.components(separatedBy: "Shape text").count == 2)
        #expect(text.coverageDescription == "Body text read")
        #expect(text.revision == OfficeTextExtractor.revision)
        #expect(text.isComplete)

        let short = try #require(TextExtractor.extract(path: path, maxCharacters: 20))
        #expect(short.text.count <= 20)
        #expect(short.truncated)
        #expect(short.coverageDescription.hasPrefix("First 20 characters"))
    }

    @Test func spreadsheetTextCells() throws {
        let fx = try Fixture()
        let shared = #"<si><t>Invoice</t></si><si><r><t xml:space="preserve">Total </t></r><r><rPr><b/></rPr><t>due</t></r></si>"#
            + #"<si><t>漢字</t><rPh sb="0" eb="2"><t>カンジ</t></rPh></si>"#
        let workbook = try #require(TextExtractor.extract(path: fx.write("book.xlsx", OfficeFixtures.xlsx(sharedStrings: shared))))
        #expect(workbook.text == "Invoice\nTotal due\n漢字")
        #expect(workbook.coverageDescription == "Text cells read; numbers and formulas not read")

        let sheets = ["Receipt", "Second", "Third"].map { #"<row><c t="inlineStr"><is><t>\#($0)</t></is></c><c><v>42</v></c></row>"# }
        let inline = try #require(TextExtractor.extract(path: fx.write("inline.xlsx", OfficeFixtures.xlsx(sharedStrings: nil, sheets: sheets)),
                                                        maxPages: 2))
        #expect(inline.text == "Receipt\nSecond")
        #expect(inline.pagesRead == 2 && inline.totalPages == 3 && !inline.isComplete)
        #expect(inline.coverageDescription == "Text cells of the first 2 of 3 sheets read; numbers not read")
    }

    @Test func slidesAreReadInNumericOrder() throws {
        let fx = try Fixture()
        let titles = (1...11).map { "Slide \($0) heading" }
        let path = try fx.write("deck.pptx", OfficeFixtures.pptx(slides: titles))
        let first = try #require(TextExtractor.extract(path: path, maxPages: 3))
        #expect(first.text == "Slide 1 heading\nSlide 2 heading\nSlide 3 heading")
        #expect(first.coverageDescription == "First 3 of 11 slides read")
        #expect(first.truncated)
        let all = try #require(TextExtractor.extract(path: path))
        #expect(all.text.components(separatedBy: "\n") == titles)
        #expect(all.coverageDescription == "All 11 slides read")
        #expect(!all.text.contains("Speaker note"))
        #expect(!all.text.contains("\t"))
    }

    @Test func openDocumentText() throws {
        let fx = try Fixture()
        let body = "<text:tracked-changes><text:changed-region><text:deletion><text:p>deleted words</text:p></text:deletion>"
            + "</text:changed-region></text:tracked-changes><text:h>Invoice</text:h><text:p>Amount<text:s/>due<text:tab/>$50.00"
            + "<office:annotation><text:p>private comment</text:p></office:annotation></text:p>"
        let text = try #require(TextExtractor.extract(path: fx.write("letter.odt", OfficeFixtures.odt(body))))
        #expect(text.text == "Invoice\nAmount due\t$50.00")
        #expect(text.coverageDescription == "Document text read")
    }

    @Test func declaredEntitiesAreRefused() throws {
        let fx = try Fixture()
        var zip = ZipWriter()
        zip.add("word/document.xml", """
        <?xml version="1.0"?><!DOCTYPE w:document [<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;">]>\
        <w:document xmlns:w="w"><w:body><w:p><w:r><w:t>&b; invoice</w:t></w:r></w:p></w:body></w:document>
        """)
        let path = try fx.write("entities.docx", zip.build())
        #expect(TextExtractor.extract(path: path) == nil)
    }

    @Test func textLayerPDFIsNotRecognizedAgain() throws {
        let fx = try Fixture()
        RenderedText.textPDF(["Invoice number 4471", "Total due $144.00"], at: fx.path("statement.pdf"))
        let text = try #require(TextExtractor.extract(path: fx.path("statement.pdf"), recognition: TextRecognizer.Options()))
        #expect(text.source == .textLayer)
        #expect(text.hasTextLayer)
        #expect(text.text.contains("4471"))
        #expect(text.revision == TextExtractor.revision)
    }

    @Test func picturesAndPreviewsNeedRecognitionToBeRead() throws {
        let fx = try Fixture()
        try fx.write("note.png", RenderedText.png(["Hello"]))
        try fx.write("Report.pages", OfficeFixtures.iWork(preview: RenderedText.jpeg(["Hello"])))
        try fx.write("Empty.key", OfficeFixtures.iWork(preview: nil))
        #expect(TextExtractor.extract(path: fx.path("note.png")) == nil)
        #expect(TextExtractor.extract(path: fx.path("Report.pages")) == nil)
        #expect(TextExtractor.extract(path: fx.path("Empty.key"), recognition: TextRecognizer.Options()) == nil, "no preview, nothing read")
        #expect(TextExtractor.canExtract("docx"))
        #expect(!TextExtractor.canExtract("pages"))
        #expect(TextExtractor.canExtract("pages", recognizingText: true))
    }

    @Test func extractionNeverChangesTheFiles() async throws {
        let fx = try Fixture()
        try fx.write("a.docx", OfficeFixtures.docx(paragraphs: OfficeFixtures.invoiceParagraphs))
        try fx.write("b.xlsx", OfficeFixtures.xlsx(sharedStrings: "<si><t>Total</t></si>"))
        try fx.write("c.pptx", OfficeFixtures.pptx(slides: ["One"]))
        try fx.write("d.pages", OfficeFixtures.iWork(preview: RenderedText.jpeg(["Invoice"])))
        try fx.write("e.png", RenderedText.png(["Receipt"]))
        let before = fx.metadataFingerprint()
        let paths = ["a.docx", "b.xlsx", "c.pptx", "d.pages", "e.png"].map(fx.path)
        await offPool {
            for path in paths { _ = TextExtractor.extract(path: path, recognition: TextRecognizer.Options()) }
        }
        #expect(fx.metadataFingerprint() == before)
    }

    @Test func coverageNamesTheSource() {
        #expect(ExtractedText(text: "x", pagesRead: 3, totalPages: 3).coverageDescription == "All 3 pages compared")
        #expect(ExtractedText(text: "x", source: .documentXML).coverageDescription == "Document text read")
        #expect(ExtractedText(text: "x", pagesRead: 2, totalPages: 5, truncated: true, hasTextLayer: false, source: .textRecognition)
            .coverageDescription == "First 2 of 5 pages read by text recognition")
        let preview = ExtractedText(text: "x", truncated: true, hasTextLayer: false, source: .previewRecognition)
        #expect(preview.coverageDescription == "Document preview only, read by text recognition")
        #expect(!preview.isComplete)
        #expect(TextSource.previewRecognition.isRecognized && !TextSource.documentXML.isRecognized)
    }
}

@Suite("Text recognition")
struct TextRecognitionTests {
    static let invoice = ["INVOICE 4471", "Bill to: Example Ltd", "Total due $144.00"]

    @Test(.enabled(OCRProbe.unavailable) { await OCRProbe.available }) func picturesAreReadOnDevice() async throws {
        let fx = try Fixture()
        let path = try fx.write("note.png", RenderedText.png(Self.invoice))
        let options = TextRecognizer.Options()
        let text = try #require(await offPool { TextExtractor.extract(path: path, recognition: options) })
        #expect(text.source == .textRecognition)
        #expect(!text.hasTextLayer)
        #expect(text.text.contains("INVOICE 4471"))
        #expect(text.text.contains("144.00"))
        #expect(text.coverageDescription == "Picture read by text recognition")
        #expect(text.revision == TextRecognizer.revision(for: options))
        #expect(text.revision.contains("fast"))
    }

    @Test(.enabled(OCRProbe.unavailable) { await OCRProbe.available }) func recognitionIsBounded() async throws {
        let fx = try Fixture()
        let path = try fx.write("wide.png", RenderedText.png(Self.invoice, width: 1400))
        let scaled = try #require(await offPool { TextRecognizer.recognizeImage(path: path, options: .init(maxPixelDimension: 900)) })
        #expect(scaled.coverageDescription == "Picture scaled to 900 pixels and read by text recognition")
        #expect(scaled.text.contains("4471"))
        let capped = try #require(await offPool { TextRecognizer.recognizeImage(path: path, maxCharacters: 5) })
        #expect(capped.text.count == 5 && capped.truncated)
        #expect(capped.coverageDescription.hasSuffix("first 5 characters kept"))
        #expect(TextRecognizer.recognizeImage(path: path, options: .init(maxSourcePixels: 1000)) == nil)
        #expect(TextRecognizer.recognizeImage(path: path, maxFileSize: 100) == nil)
        let cancel = CancellationFlag()
        cancel.cancel()
        #expect(TextRecognizer.recognizeImage(path: path, options: .init(cancel: cancel)) == nil)
    }

    @Test(.enabled(OCRProbe.unavailable) { await OCRProbe.available }) func scannedPDFPagesAreRecognized() async throws {
        let fx = try Fixture()
        let path = fx.path("scan.pdf")
        RenderedText.scannedPDF(pages: [["Page one invoice"], ["Page two total"], ["Page three hidden"], ["Page four"]], at: path)
        let layer = try #require(TextExtractor.extract(path: path))
        #expect(layer.source == .textLayer && !layer.hasTextLayer && layer.totalPages == 4)
        let options = TextRecognizer.Options(maxPages: 2)
        let text = try #require(await offPool { TextExtractor.extract(path: path, recognition: options) })
        #expect(text.source == .textRecognition && !text.hasTextLayer)
        #expect(text.pagesRead == 2 && text.totalPages == 4 && text.truncated)
        #expect(text.text.contains("Page one invoice") && text.text.contains("Page two total"))
        #expect(!text.text.contains("three"))
        #expect(text.coverageDescription == "First 2 of 4 pages read by text recognition")
        #expect(text.revision == TextExtractor.revision + "+" + TextRecognizer.revision(for: options))
    }

    @Test(.enabled(OCRProbe.unavailable) { await OCRProbe.available }) func iWorkPreviewsAreReadHonestly() async throws {
        let fx = try Fixture()
        let preview = RenderedText.jpeg(["Quarterly report", "Invoice 2026-114"])
        let reportPath = try fx.write("Report.pages", OfficeFixtures.iWork(preview: preview))
        let pages = try #require(await offPool { TextExtractor.extract(path: reportPath, recognition: .init()) })
        #expect(pages.source == .previewRecognition && !pages.hasTextLayer && !pages.isComplete)
        #expect(pages.text.contains("Quarterly report"))
        #expect(pages.coverageDescription == "First page preview only, read by text recognition")
        #expect(pages.revision.hasPrefix(OfficeTextExtractor.previewRevision + "+" + TextRecognizer.revision))

        let deckPath = try fx.write("Deck.key", OfficeFixtures.iWork(preview: preview))
        let deck = try #require(await offPool { TextExtractor.extract(path: deckPath, recognition: .init()) })
        #expect(deck.coverageDescription == "First slide preview only, read by text recognition")

        // iWork '09 kept a QuickLook PDF preview instead.
        RenderedText.scannedPDF(pages: [["Old format preview"]], at: fx.path("preview-source.pdf"))
        let legacyPreview = try Data(contentsOf: URL(fileURLWithPath: fx.path("preview-source.pdf")))
        let legacy = OfficeFixtures.iWork(preview: legacyPreview, previewName: "QuickLook/Preview.pdf")
        let oldPath = try fx.write("Old.pages", legacy)
        let old = try #require(await offPool { TextExtractor.extract(path: oldPath, recognition: .init()) })
        #expect(old.text.contains("Old format preview"))

        // Package folders are read too, but only through real subfolders.
        try fx.write("Folder.numbers/preview.jpg", preview)
        let packagePath = fx.path("Folder.numbers")
        let package = try #require(await offPool { TextExtractor.extract(path: packagePath, recognition: .init()) })
        #expect(package.coverageDescription == "First sheet preview only, read by text recognition")
        try fx.write("Elsewhere/Thumbnail.jpg", preview)
        try fx.mkdir("Linked.pages")
        try FileManager.default.createSymbolicLink(atPath: fx.path("Linked.pages/QuickLook"), withDestinationPath: fx.path("Elsewhere"))
        #expect(TextExtractor.extract(path: fx.path("Linked.pages"), recognition: .init()) == nil)
    }
}

@Suite("Content categories")
struct ContentCategoryTests {
    static let invoiceText = OfficeFixtures.invoiceParagraphs.joined(separator: "\n")

    @Test func invoiceDocumentIsAReceiptFromItsText() throws {
        let fx = try Fixture()
        try fx.write("Documents/document-0412.docx", OfficeFixtures.docx(paragraphs: OfficeFixtures.invoiceParagraphs))
        try fx.write("Documents/roadmap.docx", OfficeFixtures.docx(paragraphs: ["Roadmap", "Ship the scanner in spring and the importer later."]))
        let categorizer = Categorizer(mode: .contentAware)
        let predictions = categorizer.classify(record(fx, "Documents/document-0412.docx"))
        let receipt = try #require(predictions.first { $0.category == .receipts })
        #expect(receipt.band == .strong)
        #expect(receipt.evidenceKind == .contents)
        #expect(receipt.evidence.hasPrefix("Document text mentions “invoice”"))
        #expect(receipt.modelRevision == Categorizer.revision + "+" + OfficeTextExtractor.revision)
        #expect(receipt.coverage == "Body text read")
        #expect(predictions.contains { $0.category == .workDocuments && $0.band == .certain })
        let roadmap = categorizer.classify(record(fx, "Documents/roadmap.docx"))
        #expect(roadmap.map(\.category) == [.workDocuments])
    }

    @Test func officeNamesCountWithoutContent() throws {
        let fx = try Fixture()
        try fx.write("Invoice March.docx", OfficeFixtures.docx(paragraphs: ["Hello"]))
        let metadata = Categorizer(mode: .metadataOnly)
        #expect(!metadata.wantsContent(record(fx, "Invoice March.docx")))
        let receipt = metadata.classify(record(fx, "Invoice March.docx")).first { $0.category == .receipts }
        #expect(receipt?.band == .likely && receipt?.evidenceKind == .fileName && receipt?.coverage == nil)
    }

    @Test func evidenceNamesWhereTextCameFrom() throws {
        let fx = try Fixture()
        for name in ["capture.png", "doc.pdf", "Quote.pages", "march.txt", "bill-2026.png"] { try fx.write(name, randomData(500)) }
        let categorizer = Categorizer(mode: .contentAware)
        func receipt(_ name: String, _ text: ExtractedText) -> CategoryPrediction? {
            categorizer.classify(record(fx, name), text: text, image: nil).first { $0.category == .receipts }
        }
        let recognized = ExtractedText(text: Self.invoiceText, hasTextLayer: false, source: .textRecognition, revision: "ocr-test")
        let picture = try #require(receipt("capture.png", recognized))
        #expect(picture.band == .likely, "recognized text is capped at Likely")
        #expect(picture.evidence.hasPrefix("Text recognized in the picture mentions “invoice”"))
        #expect(picture.modelRevision == Categorizer.revision + "+ocr-test")

        let scannedText = ExtractedText(text: Self.invoiceText, pagesRead: 1, totalPages: 1, hasTextLayer: false, source: .textRecognition)
        let scanned = categorizer.classify(record(fx, "doc.pdf"), text: scannedText, image: nil)
        #expect(scanned.contains { $0.category == .scans && $0.band == .strong && $0.evidence == "PDF pages are images with no text layer" })
        #expect(scanned.first { $0.category == .receipts }?.evidence.hasPrefix("Text recognized in the scanned pages mentions") == true)

        let preview = ExtractedText(text: Self.invoiceText, truncated: true, hasTextLayer: false, source: .previewRecognition)
        #expect(receipt("Quote.pages", preview)?.evidence.hasPrefix("Text recognized in the document preview mentions") == true)

        let stored = try #require(receipt("march.txt", ExtractedText(text: Self.invoiceText)))
        #expect(stored.band == .strong && stored.evidence.hasPrefix("Mentions “invoice”"))

        let weak = ExtractedText(text: "Total paid $12.00", hasTextLayer: false, source: .textRecognition)
        #expect(receipt("bill-2026.png", weak)?.evidence.hasPrefix("Named “bill”, and text recognized in the picture mentions") == true)
        #expect(receipt("capture.png", weak) == nil)
    }

    @Test func recognitionPolicyBoundsCost() throws {
        let fx = try Fixture()
        let lines = TextRecognitionTests.invoice
        try fx.write("Camera/IMG_0001.jpg", RenderedText.jpeg(lines, cameraModel: "Test Camera"))
        try fx.write("Camera/receipt-lunch.jpg", RenderedText.jpeg(lines, cameraModel: "Test Camera"))
        try fx.write("Downloads/capture-0412.png", RenderedText.png(lines))
        try fx.write("Downloads/icon.png", RenderedText.png(["A"], width: 200))
        try fx.write("Downloads/broken.png", randomData(5000))
        try fx.write("Desktop/Screenshot 2026-01-02 at 10.00.00.png", RenderedText.png(lines, width: 200))
        func recognizes(_ name: String) -> Bool {
            let file = record(fx, name)
            return Categorizer.recognizesText(in: file, facts: ImageAnalyzer.facts(path: file.path))
        }
        #expect(!recognizes("Camera/IMG_0001.jpg"), "camera photos are not read")
        #expect(recognizes("Camera/receipt-lunch.jpg"), "named like a receipt")
        #expect(recognizes("Downloads/capture-0412.png"))
        #expect(!recognizes("Downloads/icon.png"), "too small to hold a document")
        #expect(!recognizes("Downloads/broken.png"), "undecodable")
        #expect(recognizes("Desktop/Screenshot 2026-01-02 at 10.00.00.png"), "screenshots are always read")
        let photo = Categorizer(mode: .contentAware).classify(record(fx, "Camera/IMG_0001.jpg"))
        #expect(photo.contains { $0.category == .photos && $0.evidence == "Taken with Test Camera" })
        #expect(!photo.contains { $0.category == .receipts })
    }

    @Test func wantsContentMatchesWhatIsRead() {
        let content = Categorizer(mode: .contentAware)
        #expect(content.wantsContent(fakeRecord("a.docx", size: 1_000_000)))
        #expect(content.wantsContent(fakeRecord("a.pages", size: 1_000_000)))
        #expect(content.wantsContent(fakeRecord("a.png", size: 90_000_000)), "picture headers are always read")
        #expect(content.wantsContent(fakeRecord("a.pdf", size: 60_000_000)))
        #expect(!content.wantsContent(fakeRecord("a.pdf", size: 60_000_001)))
        #expect(!content.wantsContent(fakeRecord("a.docx", size: 150_000_000)))
        #expect(!content.wantsContent(fakeRecord("a.zip", size: 1_000)))
        #expect(!content.wantsContent(fakeRecord("a.docx", size: 1_000, cloud: true)))
        #expect(!content.wantsContent(fakeRecord("a.docx", size: 1_000, flags: 0x4000_0000)), "cloud placeholders are never read")
        #expect(!Categorizer(mode: .metadataOnly).wantsContent(fakeRecord("a.docx", size: 1_000)))
    }

    @Test(.enabled(OCRProbe.unavailable) { await OCRProbe.available }) func receiptPictureIsFoundByRecognizedText() async throws {
        let fx = try Fixture()
        let lines = TextRecognitionTests.invoice
        try fx.write("Downloads/capture-0412.png", RenderedText.png(lines))
        try fx.write("Desktop/Screenshot 2026-03-01 at 10.00.00.png", RenderedText.png(lines))
        let categorizer = Categorizer(mode: .contentAware)
        let captureFile = record(fx, "Downloads/capture-0412.png")
        let shotFile = record(fx, "Desktop/Screenshot 2026-03-01 at 10.00.00.png")
        let capture = await offPool { categorizer.classify(captureFile) }
        let receipt = try #require(capture.first { $0.category == .receipts })
        #expect(receipt.band == .likely)
        #expect(receipt.evidence.hasPrefix("Text recognized in the picture mentions “invoice”"))
        #expect(receipt.coverage == "Picture read by text recognition")
        #expect(!capture.contains { $0.category == .screenshots })
        let shot = await offPool { categorizer.classify(shotFile) }
        #expect(shot.contains { $0.category == .screenshots && $0.evidence == "Named like a screenshot" })
        #expect(shot.contains { $0.category == .receipts })
    }

    @Test(.enabled(OCRProbe.unavailable) { await OCRProbe.available }) func scannedPDFStaysAScanAndCanBeAReceipt() async throws {
        let fx = try Fixture()
        try fx.mkdir("Scans")
        RenderedText.scannedPDF(pages: [TextRecognitionTests.invoice], at: fx.path("Scans/doc-0001.pdf"))
        let file = record(fx, "Scans/doc-0001.pdf")
        let predictions = await offPool { Categorizer(mode: .contentAware).classify(file) }
        let scan = try #require(predictions.first { $0.category == .scans })
        #expect(scan.band == .strong && scan.evidence == "PDF pages are images with no text layer")
        #expect(scan.coverage == "All 1 page read by text recognition")
        let receipt = try #require(predictions.first { $0.category == .receipts })
        #expect(receipt.band == .likely)
        #expect(receipt.evidence.hasPrefix("Text recognized in the scanned pages mentions"))
    }

    @Test(.enabled(OCRProbe.unavailable) { await OCRProbe.available }) func iWorkPreviewCanMakeAReceipt() async throws {
        let fx = try Fixture()
        try fx.write("Quote.pages", OfficeFixtures.iWork(preview: RenderedText.jpeg(TextRecognitionTests.invoice)))
        let file = record(fx, "Quote.pages")
        let predictions = await offPool { Categorizer(mode: .contentAware).classify(file) }
        #expect(predictions.contains { $0.category == .workDocuments })
        let receipt = try #require(predictions.first { $0.category == .receipts })
        #expect(receipt.evidence.hasPrefix("Text recognized in the document preview mentions"))
        #expect(receipt.coverage == "First page preview only, read by text recognition")
    }
}
