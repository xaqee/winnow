#!/usr/bin/env swift
// Builds a disposable demo "home" folder for trying ClearSpace without touching real files.
// Usage: swift Scripts/make-demo-home.swift /tmp/ClearSpaceDemo
// Then run a Debug build with: -ClearSpaceDemoHome /tmp/ClearSpaceDemo
import AppKit
import AVFoundation
import Foundation

let root = CommandLine.arguments.dropFirst().first ?? NSTemporaryDirectory() + "ClearSpaceDemo"
let fm = FileManager.default
try? fm.removeItem(atPath: root)

func path(_ relative: String) -> String { root + "/" + relative }

func write(_ relative: String, _ data: Data, daysAgo: Double? = nil) {
    let full = path(relative)
    try! fm.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! data.write(to: URL(fileURLWithPath: full))
    if let daysAgo { try! fm.setAttributes([.modificationDate: Date().addingTimeInterval(-daysAgo * 86_400)], ofItemAtPath: full) }
}

func noise(_ count: Int, seed: UInt64) -> Data {
    var state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
    var bytes = [UInt8](repeating: 0, count: count)
    for i in 0..<count {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        bytes[i] = UInt8(truncatingIfNeeded: state)
    }
    return Data(bytes)
}

/// A colourful synthetic "photo" so similar-image detection has real structure to compare.
func picture(width: Int, height: Int, seed: Int, tint: CGFloat = 0, type: NSBitmapImageRep.FileType, quality: Double = 0.9) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let w = CGFloat(width), h = CGFloat(height)
    NSGradient(colors: [NSColor(hue: CGFloat(seed % 10) / 10, saturation: 0.6, brightness: 0.9, alpha: 1),
                        NSColor(hue: CGFloat((seed + 4) % 10) / 10, saturation: 0.7, brightness: 0.4, alpha: 1)])!
        .draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: CGFloat(seed * 37 % 180))
    for i in 0..<9 {
        let x = CGFloat((seed * 31 + i * 97) % 100) / 100 * w
        let y = CGFloat((seed * 17 + i * 53) % 100) / 100 * h
        NSColor(hue: CGFloat((seed + i) % 7) / 7, saturation: 0.8, brightness: 0.95, alpha: 0.85).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - w * 0.12, y: y - h * 0.12, width: w * 0.24, height: h * 0.24)).fill()
    }
    if tint > 0 {
        NSColor.white.withAlphaComponent(tint).setFill()
        NSRect(x: 0, y: 0, width: w * 0.3, height: h * 0.2).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: type, properties: type == .jpeg ? [.compressionFactor: quality] : [:])!
}

/// Single-page text PDF.
func pdf(_ text: String) -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = CGDataConsumer(data: data as CFMutableData)!
    let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
    context.beginPDFPage(nil)
    let attributed = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 11)])
    let framesetter = CTFramesetterCreateWithAttributedString(attributed)
    let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), CGPath(rect: box.insetBy(dx: 54, dy: 54), transform: nil), nil)
    CTFrameDraw(frame, context)
    context.endPDFPage()
    context.closePDF()
    return data as Data
}

func invoice(number: String, total: String) -> String {
    """
    INVOICE
    Invoice number \(number)
    Bill to: Northwind Studio, 12 Harbour Road
    Date: 03/02/2026   Due date: 03/03/2026

    Item                         Qty   Unit price
    Design retainer (February)    1    1,000.00
    Hosting and support           1      100.00
    Subtotal                             1,100.00
    VAT 20%                                220.00
    Total due                     \(total) EUR

    Payment by bank transfer within 30 days. Thank you for your business.
    """
}

/// A short real clip, so video previews have frames to show (the large demo movies are noise).
func clip(_ relative: String, seed: Int, seconds: Int = 3) {
    let url = URL(fileURLWithPath: path(relative))
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let width = 640, height = 360, fps = 24
    let frame = NSBitmapImageRep(data: picture(width: width * 2, height: height * 2, seed: seed, type: .png))!.cgImage!
    let writer = try! AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 4_000_000],
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
        kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
    ])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    for index in 0..<(seconds * fps) {
        while !input.isReadyForMoreMediaData { usleep(1000) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer!), width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!), space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        // A slow pan across a picture twice the frame size.
        context.draw(frame, in: CGRect(x: -CGFloat(index) * 4, y: -CGFloat(height) / 2, width: CGFloat(width * 2), height: CGFloat(height * 2)))
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        adaptor.append(buffer!, withPresentationTime: CMTime(value: Int64(index), timescale: Int32(fps)))
    }
    input.markAsFinished()
    let finished = DispatchSemaphore(value: 0)
    writer.finishWriting { finished.signal() }
    finished.wait()
}

// Identical copies across Desktop, Downloads and Documents.
let report = noise(2_400_000, seed: 1)
write("Documents/Reports/Annual report 2025.key", report)
write("Downloads/Annual report 2025.key", report)
write("Desktop/Annual report 2025 copy.key", report)
let song = noise(8_600_000, seed: 2)
write("Music/Live at the Harbour.m4a", song)
write("Downloads/Live at the Harbour.m4a", song)
let photo = picture(width: 2400, height: 1600, seed: 3, type: .jpeg)
write("Pictures/Trips/Lisbon tram.jpg", photo)
write("Desktop/Lisbon tram.jpg", photo)
write("Downloads/IMG_4412.jpg", photo)

// Similar pictures: resized and re-saved, and an edited version.
write("Pictures/Trips/Coast at dusk.jpg", picture(width: 3000, height: 2000, seed: 5, type: .jpeg, quality: 0.92))
write("Desktop/Coast at dusk (small).jpg", picture(width: 1200, height: 800, seed: 5, type: .jpeg, quality: 0.6))
write("Pictures/Garden.png", picture(width: 1600, height: 1200, seed: 7, type: .png))
write("Pictures/Garden edited.png", picture(width: 1600, height: 1200, seed: 7, tint: 0.35, type: .png))

// Documents: the same invoice saved twice, and two invoices that differ only in the total.
write("Documents/Invoices/Invoice 2026-031.pdf", pdf(invoice(number: "2026-031", total: "1,320.00")))
write("Downloads/Invoice 2026-031 (1).pdf", pdf(invoice(number: "2026-031", total: "1,320.00") + "\n"))
write("Documents/Invoices/Invoice 2026-032.pdf", pdf(invoice(number: "2026-032", total: "1,302.00")))
write("Documents/Notes/Meeting notes.md", Data(("""
# Launch planning
We agreed to ship the storage analyzer first and keep cleanup conservative. Every recommendation must explain the owning app,
the exact path, the reason, the age, the estimated size and the rebuild cost. Similar files are review only.
""" as String).utf8))

// Screenshots: one marked by macOS metadata, one named like a screenshot.
write("Desktop/Screenshot 2026-10-02 at 09.41.12.png", picture(width: 1440, height: 900, seed: 11, type: .png))
let marked = path("Desktop/Screenshot 2026-10-02 at 09.41.12.png")
let flag = Data([0x62, 0x70, 0x6C, 0x69, 0x73, 0x74, 0x30, 0x30, 0x09, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x01,
                 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                 0x00, 0x00, 0x00, 0x00, 0x00, 0x09])
_ = flag.withUnsafeBytes { setxattr(marked, "com.apple.metadata:kMDItemIsScreenCapture", $0.baseAddress, flag.count, 0, 0) }
write("Desktop/Screen Shot 2025-12-24 at 18.02.55.png", picture(width: 1280, height: 800, seed: 13, type: .png))

// Installers, archives and large, old files.
write("Downloads/Xcode_27.1.xip", noise(14_000_000, seed: 20), daysAgo: 30)
write("Downloads/Figma-installer.dmg", noise(9_000_000, seed: 21), daysAgo: 120)
write("Downloads/project-assets.zip", noise(6_000_000, seed: 22), daysAgo: 400)
write("Movies/Exports/Product demo final.mov", noise(120_000_000, seed: 23), daysAgo: 20)
write("Movies/Old/Wedding raw footage.mov", noise(30_000_000, seed: 24), daysAgo: 800)
clip("Movies/Clips/Harbour at dusk.mov", seed: 25)

// Known cache and developer locations, measured by the reviewed rule catalog.
write("Library/Caches/Google/Chrome/Default/Cache/Cache_Data/f_000001", noise(18_000_000, seed: 30), daysAgo: 2)
write("Library/Caches/Google/Chrome/Default/Code Cache/js/index", noise(4_000_000, seed: 31), daysAgo: 2)
write("Library/Caches/com.spotify.client/Data/0a/blob", noise(22_000_000, seed: 32), daysAgo: 5)
write("Library/Application Support/Code/CachedData/abc/chrome", noise(6_000_000, seed: 33), daysAgo: 9)
write("Library/Application Support/Code/User/settings.json", Data("{}".utf8))
write("Library/Logs/OldApp/crash-2026-01-01.log", noise(800_000, seed: 34), daysAgo: 300)
write("Library/Logs/Recent/today.log", noise(10_000, seed: 35))
write("Library/Developer/Xcode/DerivedData/Harbour-fjdkslapqowieurytbnvmcxz/Build/Products/app.o", noise(48_000_000, seed: 36), daysAgo: 14)
write("Library/Developer/Xcode/DerivedData/Tram-qpwoeirutyalskdjfhgzmxncbv/Index.noindex/data", noise(26_000_000, seed: 37), daysAgo: 60)
write("Library/Developer/Xcode/Archives/2026-09-01/Harbour.xcarchive/Info.plist", noise(12_000_000, seed: 38))
write("Library/Caches/org.swift.swiftpm/repositories/grdb/pack", noise(9_000_000, seed: 39))
write("Library/Mail/V10/should-never-be-scanned", noise(1000, seed: 40))

// Per-app caches: ~/Library/Caches folders named by an app "installed" in the demo Applications folder.
func installApp(_ name: String, bundleID: String) {
    let info: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleName": name, "CFBundlePackageType": "APPL"]
    write("Applications/\(name).app/Contents/Info.plist", try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0))
}
installApp("Figma", bundleID: "com.figma.Desktop")
installApp("Zoom", bundleID: "us.zoom.xos")
write("Library/Caches/com.figma.Desktop/Cache.db", noise(14_000_000, seed: 42), daysAgo: 1)
write("Library/Caches/com.figma.Desktop/fsCachedData/0F1E", noise(5_000_000, seed: 43), daysAgo: 3)
write("Library/Caches/us.zoom.xos/Cache.db", noise(3_000_000, seed: 44), daysAgo: 6)
// Music's artwork caches (a reviewed rule) beside its own network cache, which stays.
for folder in ["MusicUIArtworkCache", "MusicUIVideoArtworkCache"] {
    write("Library/Caches/com.apple.Music/\(folder)/Cache.db", noise(3_000_000, seed: 48), daysAgo: 40)
    write("Library/Caches/com.apple.Music/\(folder)/fsCachedData/7C2E", noise(2_000_000, seed: 49), daysAgo: 40)
}
write("Library/Caches/com.apple.Music/Cache.db", noise(1_000_000, seed: 50))
// Measured but never selectable: Apple's own caches and a folder no installed app is named for.
write("Library/Caches/com.apple.helpd/index", noise(7_000_000, seed: 45), daysAgo: 1)
write("Library/Caches/GeoServices/tiles", noise(2_000_000, seed: 46), daysAgo: 4)
write("Library/Caches/com.example.Uninstalled/blob", noise(1_000_000, seed: 47), daysAgo: 90)

// A project: sized, never analyzed. Its node_modules sits beside package.json, so the Developer
// screen offers it for review; .git and the source never are.
write("Documents/Code/harbour/.git/HEAD", Data("ref: refs/heads/main".utf8))
write("Documents/Code/harbour/package.json", Data("{\"name\": \"harbour\"}".utf8), daysAgo: 200)
write("Documents/Code/harbour/node_modules/left-pad/index.js", noise(4_400_000, seed: 41), daysAgo: 200)
write("Documents/Code/harbour/assets/hero.png", photo)
write("Documents/Code/tram/Package.swift", Data("// swift-tools-version: 6.0".utf8), daysAgo: 30)
write("Documents/Code/tram/.build/debug/tram", noise(6_000_000, seed: 51), daysAgo: 30)

// A copied folder: every file identical, so Identical Copies offers it as a whole folder.
for (index, name) in ["IMG_2001.jpg", "IMG_2002.jpg", "IMG_2003.jpg"].enumerated() {
    let bytes = noise(900_000, seed: UInt64(60 + index))
    write("Pictures/Lisbon 2025/\(name)", bytes, daysAgo: 120)
    write("Documents/Backup/Lisbon 2025/\(name)", bytes, daysAgo: 120)
}

// An app to review for removal, with its own cache, settings and support data.
installApp("Sketchpad", bundleID: "com.example.Sketchpad")
write("Applications/Sketchpad.app/Contents/MacOS/Sketchpad", noise(8_000_000, seed: 52))
write("Library/Caches/com.example.Sketchpad/Cache.db", noise(2_000_000, seed: 53), daysAgo: 20)
write("Library/Preferences/com.example.Sketchpad.plist", Data("<plist/>".utf8), daysAgo: 20)
write("Library/Application Support/com.example.Sketchpad/Library.sqlite", noise(3_000_000, seed: 54), daysAgo: 20)
// Left behind by an app that is no longer installed: listed, never selectable.
write("Library/Application Support/com.oldvendor.Removed/data.bin", noise(2_500_000, seed: 55), daysAgo: 400)
write("Library/Preferences/com.oldvendor.Removed.plist", Data("<plist/>".utf8), daysAgo: 400)

print("Demo home written to \(root)")
