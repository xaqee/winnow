import Foundation

public enum ActionState: String, Sendable, Codable, Hashable {
    /// Recorded before the filesystem call. If the app stops here the outcome is unknown.
    case prepared
    case moved
    case failed
    case skipped
    /// Prepared but never confirmed. Never retried blindly.
    case ambiguous
    case restored
    /// No longer in Trash (emptied or moved elsewhere).
    case gone
}

/// One durable journal entry per filesystem object.
public struct ActionRecord: Sendable, Identifiable, Hashable, Codable {
    public let id: UUID
    public let planID: UUID
    public let itemID: String
    public let itemTitle: String
    public let section: PlanSection
    public let originalPath: String
    public var trashPath: String?
    public let identity: FileIdentity
    public let logicalSize: Int64
    public let modified: Date
    public let reasonKind: String
    public let reasonDetail: String
    public var state: ActionState
    public var message: String?
    public let createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), planID: UUID, itemID: String, itemTitle: String, section: PlanSection, originalPath: String,
                trashPath: String? = nil, identity: FileIdentity, logicalSize: Int64, modified: Date, reasonKind: String,
                reasonDetail: String, state: ActionState, message: String? = nil, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        self.planID = planID
        self.itemID = itemID
        self.itemTitle = itemTitle
        self.section = section
        self.originalPath = originalPath
        self.trashPath = trashPath
        self.identity = identity
        self.logicalSize = logicalSize
        self.modified = modified
        self.reasonKind = reasonKind
        self.reasonDetail = reasonDetail
        self.state = state
        self.message = message
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var name: String { PathPolicy.lastComponent(originalPath) }
}

public struct PlanRecord: Sendable, Hashable, Codable {
    public let id: UUID
    public let createdAt: Date
    public let ruleCatalogVersion: Int
    public let policyVersion: Int
    public let itemCount: Int
    public let logicalSize: Int64

    public init(id: UUID, createdAt: Date, ruleCatalogVersion: Int, policyVersion: Int, itemCount: Int, logicalSize: Int64) {
        self.id = id
        self.createdAt = createdAt
        self.ruleCatalogVersion = ruleCatalogVersion
        self.policyVersion = policyVersion
        self.itemCount = itemCount
        self.logicalSize = logicalSize
    }
}

/// Durable record of every mutation. Implementations must persist each call before returning.
public protocol ActionJournal: Sendable {
    func recordPlan(_ plan: PlanRecord) throws
    func insert(_ record: ActionRecord) throws
    func update(_ id: UUID, state: ActionState, trashPath: String?, message: String?) throws
    func actions() throws -> [ActionRecord]
    func plans() throws -> [PlanRecord]
}

public enum JournalError: Error, Sendable {
    case unavailable(String)
}

/// In-memory journal for tests and previews.
public final class MemoryJournal: ActionJournal, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [ActionRecord] = []
    private var planRecords: [PlanRecord] = []

    public init() {}

    public func recordPlan(_ plan: PlanRecord) throws {
        lock.withLock { planRecords.append(plan) }
    }

    public func insert(_ record: ActionRecord) throws {
        lock.withLock { records.append(record) }
    }

    public func update(_ id: UUID, state: ActionState, trashPath: String?, message: String?) throws {
        lock.withLock {
            guard let index = records.firstIndex(where: { $0.id == id }) else { return }
            records[index].state = state
            if let trashPath { records[index].trashPath = trashPath }
            records[index].message = message
            records[index].updatedAt = Date()
        }
    }

    public func actions() throws -> [ActionRecord] { lock.withLock { records } }
    public func plans() throws -> [PlanRecord] { lock.withLock { planRecords } }
}
