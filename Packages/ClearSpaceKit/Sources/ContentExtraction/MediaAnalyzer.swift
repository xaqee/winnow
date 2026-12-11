import AVFoundation
import CoreGraphics
import Domain
import FileAccess
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public struct ImageFacts: Sendable, Hashable {
    public let width: Int
    public let height: Int
    public let typeName: String
    public let hasAlpha: Bool
    public let cameraModel: String?
    public let capturedAt: String?

    public var dimensions: String { "\(width) × \(height)" }
    public var aspectRatio: Double { height > 0 ? Double(width) / Double(height) : 0 }
}

public enum ImageAnalyzer {
    public static let revision = "dhash64-v1+vnfp"
    public static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "webp", "bmp"]

    /// Header properties only; the full image is not decoded.
    public static func facts(path: String) -> ImageFacts? {
        let url = URL(fileURLWithPath: path) as CFURL
        guard let source = CGImageSourceCreateWithURL(url, [kCGImageSourceShouldCache: false] as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let model = (tiff?[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespaces)
        let uti = CGImageSourceGetType(source) as String?
        let typeName = uti.flatMap { UTType($0)?.preferredFilenameExtension?.uppercased() } ?? (path as NSString).pathExtension.uppercased()
        let swapped = orientation >= 5 && orientation <= 8
        return ImageFacts(
            width: swapped ? height : width,
            height: swapped ? width : height,
            typeName: typeName,
            hasAlpha: props[kCGImagePropertyHasAlpha] as? Bool ?? false,
            cameraModel: model?.isEmpty == false ? model : nil,
            capturedAt: exif?[kCGImagePropertyExifDateTimeOriginal] as? String
        )
    }

    /// Downsampled, orientation-corrected thumbnail with a bounded pixel budget.
    public static func thumbnail(path: String, maxPixel: Int = 256) -> CGImage? {
        let url = URL(fileURLWithPath: path) as CFURL
        guard let source = CGImageSourceCreateWithURL(url, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// 64-bit difference hash over a 9×8 grayscale reduction.
    public static func differenceHash(_ image: CGImage) -> UInt64? {
        let width = 9, height = 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var hash: UInt64 = 0
        var bit: UInt64 = 0
        for y in 0..<height {
            for x in 0..<(width - 1) {
                if pixels[y * width + x] > pixels[y * width + x + 1] { hash |= 1 << bit }
                bit += 1
            }
        }
        return hash
    }

    /// Vision feature-print distance between two thumbnails, computed on device.
    /// Distances are comparable only within one request revision and are not probabilities.
    public static func featureDistance(_ a: CGImage, _ b: CGImage) -> Float? {
        guard let pa = featurePrint(a), let pb = featurePrint(b) else { return nil }
        var distance: Float = 0
        do {
            try pa.computeDistance(&distance, to: pb)
            return distance
        } catch {
            return nil
        }
    }

    static func featurePrint(_ image: CGImage) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            return request.results?.first
        } catch {
            return nil
        }
    }

    public static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int { (a ^ b).nonzeroBitCount }
}

public struct VideoFacts: Sendable, Hashable {
    public let duration: Double
    public let width: Int
    public let height: Int
    public let frameRate: Float
    public let audioTracks: Int
    public let codec: String?

    public var dimensions: String { "\(width) × \(height)" }
    public var durationText: String {
        let total = Int(duration.rounded())
        return total >= 3600 ? String(format: "%d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}

public enum VideoAnalyzer {
    public static let revision = "frames3-dhash-v1"
    public static let videoExtensions: Set<String> = ["mov", "mp4", "m4v"]

    public static func facts(path: String) async -> VideoFacts? {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        guard let duration = try? await asset.load(.duration) else { return nil }
        let video = try? await asset.loadTracks(withMediaType: .video).first
        let audio = (try? await asset.loadTracks(withMediaType: .audio))?.count ?? 0
        var size = CGSize.zero
        var rate: Float = 0
        var codec: String?
        if let video {
            if let natural = try? await video.load(.naturalSize), let transform = try? await video.load(.preferredTransform) {
                let rect = CGRect(origin: .zero, size: natural).applying(transform)
                size = CGSize(width: abs(rect.width), height: abs(rect.height))
            }
            rate = (try? await video.load(.nominalFrameRate)) ?? 0
            if let descriptions = try? await video.load(.formatDescriptions), let first = descriptions.first {
                codec = fourCC(CMFormatDescriptionGetMediaSubType(first))
            }
        }
        return VideoFacts(duration: duration.seconds, width: Int(size.width), height: Int(size.height), frameRate: rate,
                          audioTracks: audio, codec: codec)
    }

    /// Difference hashes of frames sampled at 25%, 50% and 75% of the duration.
    public static func frameHashes(path: String, duration: Double) async -> [UInt64]? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        var hashes: [UInt64] = []
        for fraction in [0.25, 0.5, 0.75] {
            let time = CMTime(seconds: duration * fraction, preferredTimescale: 600)
            guard let frame = try? await generator.image(at: time).image,
                  let hash = ImageAnalyzer.differenceHash(frame) else { return nil }
            hashes.append(hash)
        }
        return hashes
    }

    static func fourCC(_ code: FourCharCode) -> String {
        let bytes = [UInt8((code >> 24) & 0xff), UInt8((code >> 16) & 0xff), UInt8((code >> 8) & 0xff), UInt8(code & 0xff)]
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }
}
