import Foundation

/// What counts as a large or old file. Users can tune it; it only decides what is listed for
/// review. Size or age never puts a file in a cleanup plan.
public struct LargeFileCriteria: Sendable, Hashable, Codable {
    /// Broad file kinds the list can be limited to.
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        case videos, diskImages, archives, documents, pictures, audio, other

        public var title: String {
            switch self {
            case .videos: "Videos"
            case .diskImages: String(localized: "Disk images and installers")
            case .archives: "Archives"
            case .documents: "Documents"
            case .pictures: "Pictures"
            case .audio: "Audio"
            case .other: "Other"
            }
        }

        public static func of(extension ext: String) -> Kind {
            if videoExtensions.contains(ext) { return .videos }
            if diskImageExtensions.contains(ext) { return .diskImages }
            if archiveExtensions.contains(ext) { return .archives }
            if documentExtensions.contains(ext) { return .documents }
            if pictureExtensions.contains(ext) { return .pictures }
            if audioExtensions.contains(ext) { return .audio }
            return .other
        }

        static let videoExtensions: Set<String> = ["mov", "mp4", "m4v", "avi", "mkv", "webm", "mts", "m2ts", "mpg", "mpeg", "wmv", "flv"]
        static let diskImageExtensions: Set<String> = [
            "dmg", "iso", "img", "sparseimage", "raw", "qcow2", "vmdk", "vdi", "vhd", "vhdx", "hdd", "pkg", "mpkg", "xip",
        ]
        static let archiveExtensions: Set<String> = ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "zst", "lz4"]
        static let documentExtensions: Set<String> = [
            "pdf", "doc", "docx", "pages", "key", "numbers", "xls", "xlsx", "ppt", "pptx", "txt", "rtf", "csv", "psd", "ai", "sketch",
        ]
        static let pictureExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "webp", "bmp", "dng", "cr2", "cr3", "nef", "arw", "raf"]
        static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "caf", "ogg"]
    }

    /// Files at least this big are listed whatever their age.
    public var minimumSize: Int64
    /// Whether smaller files that have not changed in a long time are listed too.
    public var includeOld: Bool
    public var oldMinimumSize: Int64
    public var oldAfterDays: Int
    /// Empty means every kind.
    public var kinds: Set<Kind>

    public init(minimumSize: Int64, includeOld: Bool, oldMinimumSize: Int64, oldAfterDays: Int, kinds: Set<Kind> = []) {
        self.minimumSize = max(1_000_000, minimumSize)
        self.includeOld = includeOld
        self.oldMinimumSize = max(1_000_000, oldMinimumSize)
        self.oldAfterDays = max(30, oldAfterDays)
        self.kinds = kinds
    }

    /// Over 100 MB, or over 20 MB and unchanged for a year.
    public static let standard = LargeFileCriteria(minimumSize: 100_000_000, includeOld: true, oldMinimumSize: 20_000_000, oldAfterDays: 365)

    public func matches(_ file: FileRecord, now: Date = Date()) -> Bool {
        guard !file.isCloudBacked else { return false }
        if !kinds.isEmpty, !kinds.contains(Kind.of(extension: file.fileExtension)) { return false }
        if file.size >= minimumSize { return true }
        guard includeOld, file.size >= oldMinimumSize else { return false }
        return file.snapshot.modified < now.addingTimeInterval(-Double(oldAfterDays) * 86_400)
    }

    /// Plain description for empty states and summaries, e.g. "over 100 MB, or over 20 MB and unchanged for a year".
    public var summary: String {
        func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        var text = "over \(size(minimumSize))"
        if includeOld { text += ", or over \(size(oldMinimumSize)) and unchanged for \(Self.describe(days: oldAfterDays))" }
        if !kinds.isEmpty {
            text += " (" + Kind.allCases.filter(kinds.contains).map { $0.title.lowercased() }.joined(separator: ", ") + ")"
        }
        return text
    }

    static func describe(days: Int) -> String {
        if days % 365 == 0 { return days == 365 ? "a year" : String(localized: "\(days / 365) years") }
        if days % 30 == 0 { return days == 30 ? "a month" : String(localized: "\(days / 30) months") }
        return String(localized: "\(days) days")
    }
}
