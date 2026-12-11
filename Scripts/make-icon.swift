#!/usr/bin/env swift
// Renders the app icon and the in-app brand mark from docs/logo.png into the asset catalog.
// Usage: swift Scripts/make-icon.swift
import AppKit
import SwiftUI

let source = "docs/logo.png"
let catalog = "App/Resources/Assets.xcassets"
let sizes: [(points: Int, scale: Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]

guard let logo = NSImage(contentsOfFile: source)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("Cannot read \(source)")
}

/// The centered square of the logo, trimmed of some background so the artwork fills the tile.
/// Small sizes crop tighter so the brush stays legible.
func artwork(pixels: Int) -> CGImage {
    let keep = pixels <= 64 ? 0.8 : 0.96
    let side = Double(min(logo.width, logo.height)) * keep
    let rect = CGRect(x: (Double(logo.width) - side) / 2, y: (Double(logo.height) - side) / 2, width: side, height: side)
    return logo.cropping(to: rect.integral)!
}

func bitmap(pixels: Int, draw: (CGContext, CGFloat) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    context.interpolationQuality = .high
    draw(context, CGFloat(pixels))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

/// macOS icon grid: artwork inset to ~80% of the canvas with a continuous corner.
func appIcon(pixels: Int) -> Data {
    bitmap(pixels: pixels) { context, s in
        let inset = s * 0.1
        let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
        let tile = RoundedRectangle(cornerRadius: rect.width * 0.225, style: .continuous).path(in: rect).cgPath

        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -s * 0.008), blur: s * 0.02, color: NSColor.black.withAlphaComponent(0.3).cgColor)
        context.addPath(tile)
        context.setFillColor(NSColor(srgbRed: 0x0A / 255, green: 0x1E / 255, blue: 0x7A / 255, alpha: 1).cgColor)
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(tile)
        context.clip()
        context.draw(artwork(pixels: pixels), in: rect)
        context.restoreGState()

        context.addPath(tile)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
        context.setLineWidth(max(1, s * 0.004))
        context.strokePath()
    }
}

/// Full-bleed square for `BrandMark`, which applies its own corner shape.
func brandMark(pixels: Int) -> Data {
    bitmap(pixels: pixels) { context, s in
        context.draw(artwork(pixels: pixels), in: CGRect(x: 0, y: 0, width: s, height: s))
    }
}

func writeContents(_ contents: [String: Any], to folder: String) {
    let json = try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    try! json.write(to: URL(fileURLWithPath: "\(folder)/Contents.json"))
}

let iconFolder = "\(catalog)/AppIcon.appiconset"
var images: [[String: String]] = []
for (points, scale) in sizes {
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try! appIcon(pixels: points * scale).write(to: URL(fileURLWithPath: "\(iconFolder)/\(name)"))
    images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
}
writeContents(["images": images, "info": ["author": "xcode", "version": 1]], to: iconFolder)

let markFolder = "\(catalog)/BrandMark.imageset"
try! FileManager.default.createDirectory(atPath: markFolder, withIntermediateDirectories: true)
let marks: [(scale: Int, pixels: Int)] = [(1, 80), (2, 160)]
for (scale, pixels) in marks {
    try! brandMark(pixels: pixels).write(to: URL(fileURLWithPath: "\(markFolder)/brandmark@\(scale)x.png"))
}
writeContents(["images": marks.map { ["idiom": "universal", "scale": "\($0.scale)x", "filename": "brandmark@\($0.scale)x.png"] },
               "info": ["author": "xcode", "version": 1]], to: markFolder)

print("Wrote \(images.count) icon images to \(iconFolder) and the brand mark to \(markFolder)")
