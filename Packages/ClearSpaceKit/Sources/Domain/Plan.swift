import Foundation

public enum PlanSection: String, Sendable, CaseIterable, Codable, Hashable {
    case duplicates, similar, caches, developer, largeFiles, apps

    public var title: String {
        switch self {
        case .duplicates: String(localized: "Identical copies")
        case .similar: String(localized: "Similar files")
        case .caches: String(localized: "App caches")
        case .developer: String(localized: "Developer storage")
        case .largeFiles: String(localized: "Large and old files")
        case .apps: "Applications"
        }
    }
}

/// One filesystem object that may move to Trash, with the metadata observed at review time.
public struct PlanTarget: Sendable, Hashable, Codable {
    public let path: String
    public let snapshot: FileSnapshot
    /// The authorized root this target was found under. The executor rejects anything outside it.
    public let scopeRoot: String
    /// Set when a reviewed cleanup rule selected this target.
    public let ruleRoot: String?
    /// Measured logical bytes, including everything inside a folder.
    public let contentSize: Int64

    public init(path: String, snapshot: FileSnapshot, scopeRoot: String, ruleRoot: String? = nil, contentSize: Int64? = nil) {
        self.path = path
        self.snapshot = snapshot
        self.scopeRoot = scopeRoot
        self.ruleRoot = ruleRoot
        self.contentSize = contentSize ?? snapshot.logicalSize
    }
}

public enum PlanReason: Sendable, Hashable {
    /// Byte-identical to `keeper`, which must remain readable and unchanged.
    case exactDuplicate(groupID: String, keeper: PlanTarget)
    /// The user compared two similar files and chose this one. Not an equality claim.
    case nearDuplicate(pairID: String, relationship: SimilarityRelationship, otherPath: String)
    case cacheRule(ruleID: String, ruleVersion: Int, ownerBundleIDs: [String], ownerName: String?, requiresOwnerClosed: Bool)
    case reviewedFile
    /// An app and the files named by its exact bundle identifier. The app must be closed.
    case appRemoval(bundleID: String, appName: String, appPath: String)
    /// A rebuildable project folder matched by a reviewed `ProjectArtifactRule`.
    case projectArtifact(ruleID: String, ruleVersion: Int)
    /// Every file in `copyFolder` is byte-identical to the file at the same place in `keeperFolder`.
    /// Targets are those files, then `copyFolder` itself once nothing else is left in it.
    case duplicateFolder(pairID: String, keeperFolder: PlanTarget, copyFolder: String)

    public var journalKind: String {
        switch self {
        case .exactDuplicate: "exact-duplicate"
        case .nearDuplicate: "near-duplicate"
        case .cacheRule: "cache-rule"
        case .reviewedFile: "reviewed-file"
        case .appRemoval: "app-removal"
        case .projectArtifact: "project-artifact"
        case .duplicateFolder: "duplicate-folder"
        }
    }

    public var journalDetail: String {
        switch self {
        case let .exactDuplicate(groupID, keeper): "group=\(groupID) keeper=\(keeper.path)"
        case let .nearDuplicate(pairID, relationship, other): "pair=\(pairID) relationship=\(relationship.rawValue) other=\(other)"
        case let .cacheRule(ruleID, version, _, _, _): "rule=\(ruleID) v\(version)"
        case .reviewedFile: "user-selected"
        case let .appRemoval(bundleID, _, appPath): "app=\(bundleID) bundle=\(appPath) scope=v\(AppRemovalScope.version)"
        case let .projectArtifact(ruleID, version): "artifact=\(ruleID) v\(version)"
        case let .duplicateFolder(pairID, keeper, copy): "pair=\(pairID) keeper=\(keeper.path) copy=\(copy)"
        }
    }
}

public struct PlanItem: Sendable, Identifiable, Hashable {
    public let id: String
    public let section: PlanSection
    public let title: String
    public let subtitle: String
    public let targets: [PlanTarget]
    public let reason: PlanReason

    public init(id: String, section: PlanSection, title: String, subtitle: String, targets: [PlanTarget], reason: PlanReason) {
        self.id = id
        self.section = section
        self.title = title
        self.subtitle = subtitle
        self.targets = targets
        self.reason = reason
    }

    public var logicalSize: Int64 { targets.reduce(0) { $0 + $1.contentSize } }

    public var owner: (bundleIDs: [String], name: String)? {
        switch reason {
        case let .cacheRule(_, _, ids, name, requiresClosed) where requiresClosed && !ids.isEmpty:
            return (ids, name ?? "the app")
        case let .appRemoval(bundleID, name, _):
            return ([bundleID], name)
        default:
            return nil
        }
    }
}

public struct PlanConflict: Sendable, Hashable {
    public let itemID: String
    public let title: String
    public let reason: String

    public init(itemID: String, title: String, reason: String) {
        self.itemID = itemID
        self.title = title
        self.reason = reason
    }
}

/// Immutable once approved. Execution revalidates every target against it.
public struct CleanupPlan: Sendable, Identifiable {
    public let id: UUID
    public let createdAt: Date
    public let ruleCatalogVersion: Int
    public let policyVersion: Int
    public let items: [PlanItem]
    /// Items dropped while flattening, with the reason shown to the user.
    public let conflicts: [PlanConflict]

    public init(id: UUID = UUID(), createdAt: Date = Date(), ruleCatalogVersion: Int, policyVersion: Int,
                items: [PlanItem], conflicts: [PlanConflict]) {
        self.id = id
        self.createdAt = createdAt
        self.ruleCatalogVersion = ruleCatalogVersion
        self.policyVersion = policyVersion
        self.items = items
        self.conflicts = conflicts
    }

    public var targetCount: Int { items.reduce(0) { $0 + $1.targets.count } }
    public var logicalSize: Int64 { items.reduce(0) { $0 + $1.logicalSize } }
}
