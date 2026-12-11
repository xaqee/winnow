import CleanupRules
import Domain
import Foundation

/// What a user-initiated export contains. Paths are left out unless the user asks for them.
public struct ExportOptions: Sendable, Hashable {
    public enum Format: String, Sendable, CaseIterable { case csv, json }

    public enum Section: String, Sendable, Hashable, CaseIterable, Codable {
        case duplicates, similar, largeFiles, downloads, caches, developer, categories, history

        public var title: String {
            switch self {
            case .duplicates: String(localized: "Identical copies")
            case .similar: String(localized: "Similar files")
            case .largeFiles: String(localized: "Large and old files")
            case .downloads: String(localized: "Installers and archives")
            case .caches: "Caches"
            case .developer: String(localized: "Developer storage")
            case .categories: String(localized: "Smart Categories")
            case .history: String(localized: "Cleanup history")
            }
        }
    }

    public var format: Format
    public var sections: Set<Section>
    /// Full paths, with the home folder shown as ~. Off: file names and scanned-location names only.
    public var includePaths: Bool

    public init(format: Format = .csv, sections: Set<Section> = Set(Section.allCases), includePaths: Bool = false) {
        self.format = format
        self.sections = sections
        self.includePaths = includePaths
    }
}

/// One exported line.
public struct ExportRow: Sendable, Hashable, Codable {
    public let section: String
    public let group: String
    public let name: String
    public let location: String
    public let bytes: Int64
    public let modified: Date?
    public let detail: String
}

/// Everything an export needs, gathered by the app from what is on screen.
public struct ExportSource: Sendable {
    public let core: CoreScanResult?
    public let content: ContentAnalysisResult?
    public let largeFiles: [FileRecord]
    public let projectArtifacts: [ProjectArtifact]
    public let history: [ActionRecord]
    public let home: String

    public init(core: CoreScanResult?, content: ContentAnalysisResult?, largeFiles: [FileRecord], projectArtifacts: [ProjectArtifact],
                history: [ActionRecord], home: String) {
        self.core = core
        self.content = content
        self.largeFiles = largeFiles
        self.projectArtifacts = projectArtifacts
        self.history = history
        self.home = home
    }
}

/// Read-only report building. Writing the file is the caller's job, to a place the user picks.
public enum FindingsExport {
    public static let formatVersion = 1

    public static func rows(_ source: ExportSource, options: ExportOptions) -> [ExportRow] {
        let locations = Dictionary((source.core?.roots ?? []).compactMap { root in root.tree.path.map { ($0, root.coverage.location.displayName) } },
                                   uniquingKeysWith: { a, _ in a })
        func place(_ path: String, root: String? = nil) -> String {
            if options.includePaths {
                let folder = (path as NSString).deletingLastPathComponent
                return PathPolicy.isWithin(folder, source.home) ? "~" + folder.dropFirst(source.home.count) : folder
            }
            if let root, let name = locations[root] { return name }
            return locations.first { PathPolicy.isWithin(path, $0.key) }?.value ?? ""
        }
        func row(_ section: ExportOptions.Section, group: String = "", _ file: FileRecord, detail: String) -> ExportRow {
            ExportRow(section: section.rawValue, group: group, name: file.name, location: place(file.path, root: file.rootPath), bytes: file.size,
                      modified: file.snapshot.modified, detail: detail)
        }

        var rows: [ExportRow] = []
        let sections = options.sections
        if sections.contains(.duplicates) {
            for group in source.core?.duplicates ?? [] {
                for copy in group.copies {
                    rows.append(row(.duplicates, group: String(group.id.prefix(12)), copy,
                                    detail: copy.path == group.suggestedKeeper ? "suggested keeper" : "verified identical copy"))
                }
            }
        }
        if sections.contains(.similar) {
            for pair in source.content?.nearDuplicates ?? [] {
                let relation = switch pair.relationship {
                case .likelyCopy: "likely copy"
                case .editedVersion: "edited version"
                case .related: "related"
                }
                rows.append(row(.similar, group: String(pair.id.prefix(12)), pair.a, detail: String(localized: "\(relation); \(pair.coverage)")))
                rows.append(row(.similar, group: String(pair.id.prefix(12)), pair.b, detail: String(localized: "\(relation); \(pair.coverage)")))
            }
        }
        if sections.contains(.largeFiles) {
            rows += source.largeFiles.map { row(.largeFiles, $0, detail: "") }
        }
        if sections.contains(.downloads) {
            rows += (source.core?.downloads ?? []).map { row(.downloads, $0, detail: "") }
        }
        if sections.contains(.caches) || sections.contains(.developer) {
            for finding in source.core?.cacheFindings ?? [] {
                let section: ExportOptions.Section = finding.rule.category == .developer ? .developer : .caches
                guard sections.contains(section) else { continue }
                rows.append(ExportRow(section: section.rawValue, group: finding.rule.id, name: finding.title,
                                      location: options.includePaths ? place(finding.location + "/x") : "", bytes: finding.allocatedSize,
                                      modified: finding.newestModification,
                                      detail: finding.isSelectable ? finding.rule.rebuild : (finding.rule.lockLabel ?? "protected")))
            }
        }
        if sections.contains(.developer) {
            for artifact in source.projectArtifacts {
                rows.append(ExportRow(section: ExportOptions.Section.developer.rawValue, group: artifact.rule.id,
                                      name: "\(artifact.projectName)/\(artifact.rule.folderName)", location: place(artifact.path, root: artifact.scopeRoot),
                                      bytes: artifact.allocatedSize, modified: artifact.projectLastChanged, detail: artifact.rule.rebuild))
            }
        }
        if sections.contains(.categories) {
            let predictions = source.content?.categories ?? source.core?.categories ?? []
            rows += predictions.map { row(.categories, group: $0.category.rawValue, $0.file, detail: String(localized: "\($0.band.title): \($0.evidence)")) }
        }
        if sections.contains(.history) {
            for record in source.history {
                rows.append(ExportRow(section: ExportOptions.Section.history.rawValue, group: record.planID.uuidString.prefix(8).description,
                                      name: record.name, location: options.includePaths ? place(record.originalPath) : "",
                                      bytes: record.logicalSize, modified: record.createdAt,
                                      detail: String(localized: "\(record.state.rawValue); \(record.reasonKind)")))
            }
        }
        return rows
    }

    /// RFC 4180 CSV. Cells that a spreadsheet would run as a formula are prefixed with an apostrophe.
    public static func csv(_ rows: [ExportRow]) -> String {
        let iso = ISO8601DateFormatter()
        var lines = ["section,group,name,location,bytes,modified,detail"]
        for row in rows {
            let fields = [row.section, row.group, row.name, row.location, String(row.bytes), row.modified.map(iso.string) ?? "", row.detail]
            lines.append(fields.map(cell).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    static func cell(_ value: String) -> String {
        var text = value
        if let first = text.first, "=+-@\t\r".contains(first) { text = "'" + text }
        guard text.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    public static func json(_ rows: [ExportRow], options: ExportOptions, generatedAt: Date = Date()) throws -> Data {
        struct Document: Encodable {
            let formatVersion: Int
            let generatedAt: Date
            let includesPaths: Bool
            let sections: [String]
            let rows: [ExportRow]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(Document(formatVersion: formatVersion, generatedAt: generatedAt, includesPaths: options.includePaths,
                                           sections: options.sections.map(\.rawValue).sorted(), rows: rows))
    }
}
