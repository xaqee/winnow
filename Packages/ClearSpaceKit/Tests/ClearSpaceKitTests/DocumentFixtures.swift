import Compression
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Builds ZIP containers in memory for document fixtures. Independent of the reader under
/// test (its own CRC-32 and layout), and able to write deliberately wrong headers.
struct ZipWriter {
    struct Item {
        var name: String
        var data: Data
        var deflate = true
        var flags: UInt16 = 0
        var method: UInt16?
        var declaredSize: UInt32?
        var crc: UInt32?
    }

    var items: [Item] = []

    mutating func add(_ name: String, _ text: String, deflate: Bool = true) {
        items.append(Item(name: name, data: Data(text.utf8), deflate: deflate))
    }

    mutating func add(_ item: Item) { items.append(item) }

    func build() -> Data {
        var archive = Data()
        var directory = Data()
        for item in items {
            let payload = item.deflate ? Self.deflate(item.data) : item.data
            let method = item.method ?? (item.deflate ? 8 : 0)
            let crc = item.crc ?? Self.crc32(item.data)
            let size = item.declaredSize ?? UInt32(item.data.count)
            let name = Data(item.name.utf8)
            let offset = UInt32(archive.count)
            let flags = UInt32(item.flags), compressed = UInt32(payload.count), nameLength = UInt32(name.count)
            // Local header: signature, version, flags, method, time+date, CRC, sizes, name and extra lengths.
            archive.le((0x0403_4B50, 4), (20, 2), (flags, 2), (UInt32(method), 2), (0, 4), (crc, 4), (compressed, 4), (size, 4),
                       (nameLength, 2), (0, 2))
            archive.append(name)
            archive.append(payload)
            // Central record: as above plus comment length, disk, attributes and the local header offset.
            directory.le((0x0201_4B50, 4), (20, 2), (20, 2), (flags, 2), (UInt32(method), 2), (0, 4), (crc, 4), (compressed, 4),
                         (size, 4), (nameLength, 2), (0, 2), (0, 2), (0, 2), (0, 2), (0, 4), (offset, 4))
            directory.append(name)
        }
        let directoryOffset = UInt32(archive.count)
        archive.append(directory)
        archive.le((0x0605_4B50, 4), (0, 2), (0, 2), (UInt32(items.count), 2), (UInt32(items.count), 2),
                   (UInt32(directory.count), 4), (directoryOffset, 4), (0, 2))
        return archive
    }

    /// Raw DEFLATE (no zlib header), as ZIP stores it.
    static func deflate(_ data: Data) -> Data {
        let capacity = data.count + 4096
        var output = Data(count: capacity)
        let written = output.withUnsafeMutableBytes { out in
            data.withUnsafeBytes { input in
                compression_encode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, capacity,
                                          input.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        precondition(written > 0, "deflate failed")
        return output.prefix(written)
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 1 ? 0xEDB8_8320 : 0) }
        }
        return ~crc
    }
}

extension Data {
    /// Appends little-endian fields given as (value, byte count).
    mutating func le(_ fields: (UInt32, Int)...) {
        for (value, bytes) in fields {
            for index in 0..<bytes { append(UInt8(truncatingIfNeeded: value >> (8 * UInt32(index)))) }
        }
    }

    mutating func setLE(_ value: UInt32, _ bytes: Int, at offset: Int) {
        for index in 0..<bytes { self[startIndex + offset + index] = UInt8(truncatingIfNeeded: value >> (8 * UInt32(index))) }
    }

    /// Offset of the end-of-central-directory record in a fixture written by `ZipWriter`.
    var endRecordOffset: Int { count - 22 }
}

/// Minimal Office Open XML and OpenDocument packages.
enum OfficeFixtures {
    static let invoiceParagraphs = ["INVOICE", "Invoice number 4471", "Bill to: Example Ltd", "Subtotal $120.00", "Total due $144.00"]

    static func docx(paragraphs: [String], extraBody: String = "") -> Data {
        let body = paragraphs.map { "<w:p><w:r><w:t xml:space=\"preserve\">\(escape($0))</w:t></w:r></w:p>" }.joined()
        var zip = ZipWriter()
        zip.add("[Content_Types].xml", #"<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>"#)
        zip.add("_rels/.rels", #"<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"/>"#)
        zip.add("word/document.xml", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>\(body)\(extraBody)<w:sectPr/></w:body></w:document>
        """)
        return zip.build()
    }

    static func xlsx(sharedStrings: String?, sheets: [String] = []) -> Data {
        var zip = ZipWriter()
        zip.add("[Content_Types].xml", #"<?xml version="1.0"?><Types/>"#)
        zip.add("xl/workbook.xml", #"<?xml version="1.0"?><workbook/>"#)
        if let sharedStrings {
            zip.add("xl/sharedStrings.xml", #"<?xml version="1.0"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">"#
                + sharedStrings + "</sst>")
        }
        for (index, rows) in sheets.enumerated() {
            zip.add("xl/worksheets/sheet\(index + 1).xml", #"<?xml version="1.0"?><worksheet><sheetData>"# + rows + "</sheetData></worksheet>")
        }
        return zip.build()
    }

    static func pptx(slides: [String]) -> Data {
        var zip = ZipWriter()
        zip.add("[Content_Types].xml", #"<?xml version="1.0"?><Types/>"#)
        zip.add("ppt/presentation.xml", #"<?xml version="1.0"?><p:presentation xmlns:p="p"/>"#)
        // Written out of order so the reader has to sort slide10 after slide2.
        for (index, title) in slides.enumerated().reversed() {
            zip.add("ppt/slides/slide\(index + 1).xml", """
            <?xml version="1.0"?><p:sld xmlns:p="p" xmlns:a="a"><p:cSld><p:spTree><p:sp><p:txBody>\
            <a:p><a:pPr><a:tabLst><a:tab pos="1"/></a:tabLst></a:pPr><a:r><a:rPr lang="en-US"/><a:t>\(escape(title))</a:t></a:r></a:p>\
            </p:txBody></p:sp></p:spTree></p:cSld></p:sld>
            """)
        }
        zip.add("ppt/notesSlides/notesSlide1.xml", #"<?xml version="1.0"?><p:notes xmlns:p="p" xmlns:a="a"><a:t>Speaker note</a:t></p:notes>"#)
        return zip.build()
    }

    static func odt(_ body: String) -> Data {
        var zip = ZipWriter()
        zip.add("mimetype", "application/vnd.oasis.opendocument.text", deflate: false)
        zip.add("content.xml", """
        <?xml version="1.0" encoding="UTF-8"?><office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" \
        xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"><office:body><office:text>\(body)</office:text></office:body></office:document-content>
        """)
        return zip.build()
    }

    /// A single-file iWork document: opaque `.iwa` streams plus a preview picture.
    static func iWork(preview: Data?, previewName: String = "preview.jpg") -> Data {
        var zip = ZipWriter()
        zip.add(ZipWriter.Item(name: "Index/Document.iwa", data: randomData(4000, seed: 9), deflate: false))
        zip.add(ZipWriter.Item(name: "Metadata/DocumentIdentifier", data: Data("4C2E".utf8), deflate: false))
        if let preview { zip.add(ZipWriter.Item(name: previewName, data: preview, deflate: false)) }
        return zip.build()
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}

/// Pictures and PDFs with rendered text, for text recognition.
enum RenderedText {
    static func image(_ lines: [String], width: Int = 1400, fontSize: CGFloat = 44) -> CGImage {
        let lineHeight = Int(fontSize * 1.8)
        let height = max(300, lineHeight * (lines.count + 2))
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        draw(lines, in: context, top: CGFloat(height - lineHeight), left: fontSize, fontSize: fontSize)
        return context.makeImage()!
    }

    static func draw(_ lines: [String], in context: CGContext, top: CGFloat, left: CGFloat, fontSize: CGFloat) {
        let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]
        var baseline = top
        for line in lines {
            context.textPosition = CGPoint(x: left, y: baseline)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: attributes)), context)
            baseline -= fontSize * 1.8
        }
    }

    static func encoded(_ image: CGImage, type: UTType, properties: [CFString: Any] = [:]) -> Data {
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        precondition(CGImageDestinationFinalize(destination))
        return data as Data
    }

    static func png(_ lines: [String], width: Int = 1400) -> Data {
        encoded(image(lines, width: width), type: .png)
    }

    static func jpeg(_ lines: [String], cameraModel: String? = nil) -> Data {
        var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        if let cameraModel { properties[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFModel: cameraModel] }
        return encoded(image(lines), type: .jpeg, properties: properties)
    }

    /// A PDF whose pages are pictures only, like a scanner's output: no text layer.
    static func scannedPDF(pages: [[String]], at path: String) {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(URL(fileURLWithPath: path) as CFURL, mediaBox: &box, nil)!
        for lines in pages {
            context.beginPDFPage(nil)
            let page = image(lines, width: 1224, fontSize: 40)
            let height = 612 * CGFloat(page.height) / CGFloat(page.width)
            context.draw(page, in: CGRect(x: 0, y: 792 - height, width: 612, height: height))
            context.endPDFPage()
        }
        context.closePDF()
    }

    /// A PDF with a real text layer.
    static func textPDF(_ lines: [String], at path: String) {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(URL(fileURLWithPath: path) as CFURL, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        draw(lines, in: context, top: 720, left: 72, fontSize: 18)
        context.endPDFPage()
        context.closePDF()
    }
}
