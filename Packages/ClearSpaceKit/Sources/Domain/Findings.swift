import Foundation

// MARK: - Exact duplicates

public enum DuplicateWarning: String, Sendable, Hashable, Codable {
    /// Bytes match but Finder tags or resource forks differ.
    case metadataDiffers
    /// Copies live on more than one drive.
    case spansVolumes
}

/// Files whose complete contents were compared byte for byte.
public struct DuplicateGroup: Sendable, Identifiable, Hashable, Codable {
    public let id: String
    public let contentHash: String
    public let eachSize: Int64
    public let copies: [FileRecord]
    public let suggestedKeeper: String
    public let warnings: [DuplicateWarning]
    public let verifiedAt: Date

    public init(id: String, contentHash: String, eachSize: Int64, copies: [FileRecord], suggestedKeeper: String,
                warnings: [DuplicateWarning], verifiedAt: Date) {
        self.id = id
        self.contentHash = contentHash
        self.eachSize = eachSize
        self.copies = copies
        self.suggestedKeeper = suggestedKeeper
        self.warnings = warnings
        self.verifiedAt = verifiedAt
    }

    public var reclaimableSize: Int64 { eachSize * Int64(max(0, copies.count - 1)) }
    public var displayName: String { copies.first(where: { $0.path == suggestedKeeper })?.name ?? copies.first?.name ?? "" }
    public var volumeNames: [String] { Array(Set(copies.map(\.volumeName))).sorted() }

    /// Copies the app may propose for Trash when the user opens the group. Never the keeper,
    /// never the only copy on a drive, and nothing when metadata differs.
    public func proposedExtras(keeper: String) -> [FileRecord] {
        guard !warnings.contains(.metadataDiffers) else { return [] }
        let keeperVolume = copies.first { $0.path == keeper }?.volumeName
        var keptPerVolume: Set<String> = keeperVolume.map { [$0] } ?? []
        var result: [FileRecord] = []
        for copy in copies where copy.path != keeper {
            if keptPerVolume.contains(copy.volumeName) {
                result.append(copy)
            } else {
                keptPerVolume.insert(copy.volumeName)
            }
        }
        return result
    }
}

/// Two folders whose every file was compared byte for byte and found identical, with the same
/// names in the same places and nothing else inside either.
public struct DuplicateFolderPair: Sendable, Identifiable, Hashable, Codable {
    public let id: String
    public let a: String
    public let b: String
    /// The scanned locations each folder was found in; cleanup stays inside them.
    public let aRoot: String
    public let bRoot: String
    /// Paths of the files, relative to each folder.
    public let files: [String]
    public let totalSize: Int64
    public let verifiedAt: Date

    public init(id: String, a: String, b: String, aRoot: String, bRoot: String, files: [String], totalSize: Int64, verifiedAt: Date) {
        self.id = id
        self.a = a
        self.b = b
        self.aRoot = aRoot
        self.bRoot = bRoot
        self.files = files
        self.totalSize = totalSize
        self.verifiedAt = verifiedAt
    }

    public var name: String { PathPolicy.lastComponent(a) }
}

// MARK: - Similar files (review only)

public enum MediaKind: String, Sendable, Hashable, Codable, CaseIterable { case image, document, video }

public enum SimilarityRelationship: String, Sendable, Hashable, Codable {
    /// Same picture, document text, or footage in a different size or encoding.
    case likelyCopy
    /// Strong overlap with meaningful differences (numbers, edits, crops).
    case editedVersion
    /// Same topic or template. Never a space-saving suggestion.
    case related
}

public struct FactDifference: Sendable, Hashable, Codable {
    public let label: String
    public let a: String
    public let b: String
    public let differs: Bool

    public init(label: String, a: String, b: String) {
        self.label = label
        self.a = a
        self.b = b
        self.differs = a != b
    }
}

public struct NearDuplicatePair: Sendable, Identifiable, Hashable, Codable {
    public let id: String
    public let media: MediaKind
    public let relationship: SimilarityRelationship
    public let a: FileRecord
    public let b: FileRecord
    public let aFacts: String
    public let bFacts: String
    /// What was actually compared ("All 3 pages", "3 frames sampled").
    public let coverage: String
    /// What the comparison cannot tell you.
    public let limitation: String
    public let evidence: [String]
    public let differences: [FactDifference]
    public let analysisRevision: String

    public init(id: String, media: MediaKind, relationship: SimilarityRelationship, a: FileRecord, b: FileRecord,
                aFacts: String, bFacts: String, coverage: String, limitation: String, evidence: [String],
                differences: [FactDifference], analysisRevision: String) {
        self.id = id
        self.media = media
        self.relationship = relationship
        self.a = a
        self.b = b
        self.aFacts = aFacts
        self.bFacts = bFacts
        self.coverage = coverage
        self.limitation = limitation
        self.evidence = evidence
        self.differences = differences
        self.analysisRevision = analysisRevision
    }

    public var isActionable: Bool { relationship != .related }
    /// What a removal could save at most: the smaller of the two files.
    public var potentialSize: Int64 { min(a.size, b.size) }
}

// MARK: - Smart Categories (virtual labels, never deletion reasons)

public enum CategoryID: String, Sendable, CaseIterable, Codable, Hashable {
    case screenshots, receipts, scans, photos, workDocuments, installers, archives, videos

    public var title: String {
        switch self {
        case .screenshots: "Screenshots"
        case .receipts: String(localized: "Invoices and receipts")
        case .scans: String(localized: "Scanned pages")
        case .photos: String(localized: "Camera photos")
        case .workDocuments: String(localized: "Work documents")
        case .installers: "Installers"
        case .archives: "Archives"
        case .videos: String(localized: "Videos and recordings")
        }
    }
}

public enum EvidenceKind: String, Sendable, Hashable, Codable {
    case fileType, systemMetadata, fileName, contents, imageMetadata
}

public enum ScoreBand: Int, Sendable, Comparable, Hashable, Codable {
    case possible = 1, likely, strong, certain

    public static func < (lhs: ScoreBand, rhs: ScoreBand) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .possible: "Possible"
        case .likely: "Likely"
        case .strong: String(localized: "Strong match")
        case .certain: String(localized: "File type")
        }
    }
}

public struct CategoryPrediction: Sendable, Identifiable, Hashable, Codable {
    public let file: FileRecord
    public let category: CategoryID
    public let band: ScoreBand
    public let evidence: String
    public let evidenceKind: EvidenceKind
    /// Classifier revision, plus the extraction revision when the evidence came from contents.
    public let modelRevision: String
    /// How much of the file the content evidence covers; nil for metadata evidence.
    public let coverage: String?

    public init(file: FileRecord, category: CategoryID, band: ScoreBand, evidence: String, evidenceKind: EvidenceKind, modelRevision: String,
                coverage: String? = nil) {
        self.file = file
        self.category = category
        self.band = band
        self.evidence = evidence
        self.evidenceKind = evidenceKind
        self.modelRevision = modelRevision
        self.coverage = coverage
    }

    public var id: String { category.rawValue + "|" + file.path }
    /// Predictions derived from file type alone are facts and need no confirmation.
    public var needsConfirmation: Bool { band != .certain }
}

public enum CategoryDecision: String, Sendable, Codable, Hashable { case confirmed, rejected }

// MARK: - Cache and developer rules

public enum RuleCategory: String, Sendable, Codable, Hashable {
    case appCache, browserCache, logs, developer
    /// Per-user caches in ~/Library/Caches matched to an app by bundle identifier, plus
    /// macOS caches that are measured but never selectable.
    case systemCache
}

public enum RuleSafety: String, Sendable, Codable, Hashable { case regenerableKnown, manualReview, sharedOrAmbiguous, protected }

public enum MemberStrategy: Sendable, Hashable, Codable {
    /// Children of each listed subpath (relative to the rule root; "" is the root itself).
    case contents(subpaths: [String])
    /// One finding per immediate subfolder, moved as a whole (e.g. DerivedData/Project-hash).
    case eachSubfolder
    /// Regular files older than the given number of days.
    case filesOlderThan(days: Int)
    /// Measured and explained, never selectable.
    case reportOnly
    /// One finding per immediate subfolder named exactly by an installed app's bundle
    /// identifier; that folder's children are the members and the folder itself stays.
    /// Apple-named and unidentified subfolders are measured but never selectable.
    case perAppFolders
    /// Only these immediate subfolders, each moved whole as one member, so a cache database
    /// always moves together with its log. The rule root and everything else in it stay.
    case namedSubfolders([String])
}

public struct CleanupRule: Sendable, Hashable, Identifiable, Codable {
    public let id: String
    public let version: Int
    public let category: RuleCategory
    public let name: String
    public let ownerBundleIDs: [String]
    public let ownerName: String?
    /// Tilde-relative root such as "~/Library/Caches/Google/Chrome".
    public let root: String
    public let strategy: MemberStrategy
    public let safety: RuleSafety
    public let requiresOwnerClosed: Bool
    /// What happens after removal, in plain language.
    public let rebuild: String
    public let lockLabel: String?

    public init(id: String, version: Int, category: RuleCategory, name: String, ownerBundleIDs: [String], ownerName: String?,
                root: String, strategy: MemberStrategy, safety: RuleSafety, requiresOwnerClosed: Bool, rebuild: String,
                lockLabel: String? = nil) {
        self.id = id
        self.version = version
        self.category = category
        self.name = name
        self.ownerBundleIDs = ownerBundleIDs
        self.ownerName = ownerName
        self.root = root
        self.strategy = strategy
        self.safety = safety
        self.requiresOwnerClosed = requiresOwnerClosed
        self.rebuild = rebuild
        self.lockLabel = lockLabel
    }

    public var isSelectable: Bool {
        if case .reportOnly = strategy { return false }
        return safety == .regenerableKnown || safety == .manualReview
    }

    public func resolvedRoot(home: String) -> String {
        root.hasPrefix("~") ? home + root.dropFirst() : root
    }
}

public struct RuleMember: Sendable, Hashable, Codable {
    public let path: String
    public let snapshot: FileSnapshot
    /// The exact catalog folder this member may be removed from.
    public let allowedRoot: String
    /// Measured logical bytes, including a folder's contents.
    public let logicalSize: Int64

    public init(path: String, snapshot: FileSnapshot, allowedRoot: String, logicalSize: Int64? = nil) {
        self.path = path
        self.snapshot = snapshot
        self.allowedRoot = allowedRoot
        self.logicalSize = logicalSize ?? snapshot.logicalSize
    }
}

/// One folder inside a locked finding, listed so the user can see what it holds. Never a target.
public struct CacheFolder: Sendable, Identifiable, Hashable, Codable {
    public let path: String
    public let allocatedSize: Int64
    public let newestModification: Date?
    /// Some contents could not be read, so the size is a lower bound.
    public let isPartlyUnreadable: Bool

    public init(path: String, allocatedSize: Int64, newestModification: Date?, isPartlyUnreadable: Bool) {
        self.path = path
        self.allocatedSize = allocatedSize
        self.newestModification = newestModification
        self.isPartlyUnreadable = isPartlyUnreadable
    }

    public var id: String { path }
    public var name: String { PathPolicy.lastComponent(path) }
}

public struct CacheFinding: Sendable, Identifiable, Hashable, Codable {
    public let id: String
    public let rule: CleanupRule
    public let title: String
    /// The rule root this finding was measured under; mutations must stay inside it.
    public let ruleRoot: String
    public let location: String
    public let logicalSize: Int64
    public let allocatedSize: Int64
    public let itemCount: Int
    public let newestModification: Date?
    /// Frozen membership: only these objects can move. New children are never swept in.
    public let members: [RuleMember]
    /// What a locked finding contains, largest first. Informational only.
    public let breakdown: [CacheFolder]

    public init(id: String, rule: CleanupRule, title: String, ruleRoot: String, location: String, logicalSize: Int64,
                allocatedSize: Int64, itemCount: Int, newestModification: Date?, members: [RuleMember], breakdown: [CacheFolder] = []) {
        self.id = id
        self.rule = rule
        self.title = title
        self.ruleRoot = ruleRoot
        self.location = location
        self.logicalSize = logicalSize
        self.allocatedSize = allocatedSize
        self.itemCount = itemCount
        self.newestModification = newestModification
        self.members = members
        self.breakdown = breakdown
    }

    public var isSelectable: Bool { rule.isSelectable && !members.isEmpty }
}
