import Domain
import Foundation
import GRDB

/// Where local data lives. The action journal is kept apart from the rebuildable index
/// so clearing or rebuilding scan data never discards recovery evidence.
public struct StorageLocations: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static func applicationSupport() throws -> StorageLocations {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let dir = base.appendingPathComponent("ClearSpace", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return StorageLocations(directory: dir)
    }

    public var journalURL: URL { directory.appendingPathComponent("Journal.sqlite") }
    public var indexURL: URL { directory.appendingPathComponent("Index.sqlite") }
    /// Saved scan results. A cache: deleting it only means scanning again.
    public var scanIndexURL: URL { directory.appendingPathComponent("ScanIndex.sqlite") }
}

// MARK: - Journal

struct PlanRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cleanup_plans"
    var id: String
    var createdAt: Date
    var ruleCatalogVersion: Int
    var policyVersion: Int
    var itemCount: Int
    var logicalSize: Int64

    enum CodingKeys: String, CodingKey {
        case id, createdAt = "created_at", ruleCatalogVersion = "rule_catalog_version", policyVersion = "policy_version",
             itemCount = "item_count", logicalSize = "logical_size"
    }
}

struct ActionRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cleanup_actions"
    var id: String
    var planID: String
    var itemID: String
    var itemTitle: String
    var section: String
    var originalPath: String
    var trashPath: String?
    var expectedDevice: Int64
    var expectedInode: Int64
    var logicalSize: Int64
    var modified: Double
    var reasonKind: String
    var reasonDetail: String
    var state: String
    var message: String?
    var createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, planID = "plan_id", itemID = "item_id", itemTitle = "item_title", section, originalPath = "original_path",
             trashPath = "trash_path", expectedDevice = "expected_device", expectedInode = "expected_inode",
             logicalSize = "logical_size", modified, reasonKind = "reason_kind", reasonDetail = "reason_detail", state, message,
             createdAt = "created_at", updatedAt = "updated_at"
    }

    init(_ record: ActionRecord) {
        id = record.id.uuidString
        planID = record.planID.uuidString
        itemID = record.itemID
        itemTitle = record.itemTitle
        section = record.section.rawValue
        originalPath = record.originalPath
        trashPath = record.trashPath
        expectedDevice = record.identity.device
        expectedInode = Int64(bitPattern: record.identity.inode)
        logicalSize = record.logicalSize
        modified = record.modified.timeIntervalSince1970
        reasonKind = record.reasonKind
        reasonDetail = record.reasonDetail
        state = record.state.rawValue
        message = record.message
        createdAt = record.createdAt
        updatedAt = record.updatedAt
    }

    var record: ActionRecord? {
        guard let id = UUID(uuidString: id), let planID = UUID(uuidString: planID) else { return nil }
        return ActionRecord(
            id: id, planID: planID, itemID: itemID, itemTitle: itemTitle, section: PlanSection(rawValue: section) ?? .largeFiles,
            originalPath: originalPath, trashPath: trashPath,
            identity: FileIdentity(device: expectedDevice, inode: UInt64(bitPattern: expectedInode)), logicalSize: logicalSize,
            modified: Date(timeIntervalSince1970: modified), reasonKind: reasonKind, reasonDetail: reasonDetail,
            state: ActionState(rawValue: state) ?? .ambiguous, message: message, createdAt: createdAt, updatedAt: updatedAt
        )
    }
}

/// Durable GRDB-backed action journal with full synchronous writes.
public final class JournalStore: ActionJournal, Sendable {
    let queue: DatabaseQueue

    public init(url: URL) throws {
        var config = Configuration()
        config.foreignKeysEnabled = true
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA synchronous = FULL")
        }
        queue = try DatabaseQueue(path: url.path, configuration: config)
        try Self.migrator.migrate(queue)
    }

    /// In-memory journal for previews and tests.
    public init() throws {
        queue = try DatabaseQueue()
        try Self.migrator.migrate(queue)
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "cleanup_plans") { t in
                t.primaryKey("id", .text)
                t.column("created_at", .datetime).notNull()
                t.column("rule_catalog_version", .integer).notNull()
                t.column("policy_version", .integer).notNull()
                t.column("item_count", .integer).notNull()
                t.column("logical_size", .integer).notNull()
            }
            try db.create(table: "cleanup_actions") { t in
                t.primaryKey("id", .text)
                t.column("plan_id", .text).notNull().references("cleanup_plans", onDelete: .cascade)
                t.column("item_id", .text).notNull()
                t.column("item_title", .text).notNull()
                t.column("section", .text).notNull()
                t.column("original_path", .text).notNull()
                t.column("trash_path", .text)
                t.column("expected_device", .integer).notNull()
                t.column("expected_inode", .integer).notNull()
                t.column("logical_size", .integer).notNull()
                t.column("modified", .double).notNull()
                t.column("reason_kind", .text).notNull()
                t.column("reason_detail", .text).notNull()
                t.column("state", .text).notNull()
                t.column("message", .text)
                t.column("created_at", .datetime).notNull()
                t.column("updated_at", .datetime).notNull()
            }
            try db.create(index: "cleanup_actions_plan_state", on: "cleanup_actions", columns: ["plan_id", "state"])
        }
        return migrator
    }

    public func recordPlan(_ plan: PlanRecord) throws {
        try queue.write { db in
            try PlanRow(id: plan.id.uuidString, createdAt: plan.createdAt, ruleCatalogVersion: plan.ruleCatalogVersion,
                        policyVersion: plan.policyVersion, itemCount: plan.itemCount, logicalSize: plan.logicalSize).insert(db)
        }
    }

    public func insert(_ record: ActionRecord) throws {
        try queue.write { db in try ActionRow(record).insert(db) }
    }

    public func update(_ id: UUID, state: ActionState, trashPath: String?, message: String?) throws {
        try queue.write { db in
            guard var row = try ActionRow.fetchOne(db, key: id.uuidString) else { return }
            row.state = state.rawValue
            if let trashPath { row.trashPath = trashPath }
            row.message = message
            row.updatedAt = Date()
            try row.update(db)
        }
    }

    public func actions() throws -> [ActionRecord] {
        try queue.read { db in
            try ActionRow.order(Column("created_at").desc).fetchAll(db).compactMap(\.record)
        }
    }

    public func plans() throws -> [PlanRecord] {
        try queue.read { db in
            try PlanRow.order(Column("created_at").desc).fetchAll(db).compactMap { row in
                UUID(uuidString: row.id).map {
                    PlanRecord(id: $0, createdAt: row.createdAt, ruleCatalogVersion: row.ruleCatalogVersion,
                               policyVersion: row.policyVersion, itemCount: row.itemCount, logicalSize: row.logicalSize)
                }
            }
        }
    }

    /// Removes cleanups older than `days` from history and returns how many were removed. Never
    /// touches Trash itself. A cleanup with anything still in Trash, or whose outcome is unknown,
    /// is kept so it can still be restored or checked.
    @discardableResult
    public func prune(olderThan days: Int, now: Date = Date()) throws -> Int {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let keep = [ActionState.moved, .ambiguous, .prepared].map(\.rawValue)
        return try queue.write { db in
            let restorable = try String.fetchAll(db, ActionRow.select(Column("plan_id"), as: String.self)
                .filter(keep.contains(Column("state"))).distinct())
            return try PlanRow.filter(Column("created_at") < cutoff).filter(!restorable.contains(Column("id"))).deleteAll(db)
        }
    }

    public func clearAll() throws {
        try queue.write { db in _ = try PlanRow.deleteAll(db) }
    }
}

// MARK: - Index (rebuildable): category corrections

struct OverrideRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "category_overrides"
    var path: String
    var categoryID: String
    var decision: String
    var taxonomyVersion: String
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case path, categoryID = "category_id", decision, taxonomyVersion = "taxonomy_version", createdAt = "created_at"
    }
}

/// User corrections to Smart Categories. Local only, never exported unless asked.
public final class CategoryOverrideStore: Sendable {
    let queue: DatabaseQueue

    public init(url: URL) throws {
        queue = try DatabaseQueue(path: url.path)
        try Self.migrator.migrate(queue)
    }

    public init() throws {
        queue = try DatabaseQueue()
        try Self.migrator.migrate(queue)
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "category_overrides") { t in
                t.column("path", .text).notNull()
                t.column("category_id", .text).notNull()
                t.column("decision", .text).notNull()
                t.column("taxonomy_version", .text).notNull()
                t.column("created_at", .datetime).notNull()
                t.primaryKey(["path", "category_id"])
            }
        }
        return migrator
    }

    public func set(_ decision: CategoryDecision?, path: String, category: CategoryID, taxonomyVersion: String) throws {
        try queue.write { db in
            if let decision {
                try OverrideRow(path: path, categoryID: category.rawValue, decision: decision.rawValue,
                                taxonomyVersion: taxonomyVersion, createdAt: Date()).save(db)
            } else {
                _ = try OverrideRow.deleteOne(db, key: ["path": path, "category_id": category.rawValue])
            }
        }
    }

    public func all() throws -> [String: CategoryDecision] {
        try queue.read { db in
            var result: [String: CategoryDecision] = [:]
            for row in try OverrideRow.fetchAll(db) {
                if let decision = CategoryDecision(rawValue: row.decision) { result[row.categoryID + "|" + row.path] = decision }
            }
            return result
        }
    }

    public func clearAll() throws {
        try queue.write { db in _ = try OverrideRow.deleteAll(db) }
    }
}

// MARK: - Scan index (rebuildable): the last finished scan

struct ScanRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "scan_snapshots"
    var id: String
    var finishedAt: Date
    var storedAt: Date
    var formatVersion: Int
    var payload: Data

    enum CodingKeys: String, CodingKey {
        case id, finishedAt = "finished_at", storedAt = "stored_at", formatVersion = "format_version", payload
    }
}

public struct StoredScan: Sendable {
    public let finishedAt: Date
    public let storedAt: Date
    public let formatVersion: Int
    public let payload: Data
}

/// Keeps the most recent scan so results survive a relaunch. Holds names, paths, sizes and
/// fingerprints only, never file contents. Separate from the journal, so clearing or losing it
/// never touches recovery history.
public final class ScanIndexStore: Sendable {
    let queue: DatabaseQueue
    public let url: URL?

    public init(url: URL) throws {
        self.url = url
        queue = try DatabaseQueue(path: url.path)
        try Self.migrator.migrate(queue)
    }

    public init() throws {
        url = nil
        queue = try DatabaseQueue()
        try Self.migrator.migrate(queue)
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "scan_snapshots") { t in
                t.primaryKey("id", .text)
                t.column("finished_at", .datetime).notNull()
                t.column("stored_at", .datetime).notNull()
                t.column("format_version", .integer).notNull()
                t.column("payload", .blob).notNull()
            }
        }
        migrator.registerMigration("v2-volume-readings") { db in
            try db.create(table: "volume_readings") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("recorded_at", .datetime).notNull().indexed()
                t.column("volume_name", .text).notNull()
                t.column("total", .integer).notNull()
                t.column("available", .integer).notNull()
            }
        }
        return migrator
    }

    // MARK: Volume readings (free space over time)

    /// Adds a reading unless one was taken within `minimumInterval`. Returns whether it was stored.
    @discardableResult
    public func record(_ reading: VolumeReading, minimumInterval: TimeInterval = 3 * 3_600) throws -> Bool {
        try queue.write { db in
            // Any reading within the interval, before or after, counts as recent.
            let nearby = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM volume_readings WHERE recorded_at > ? AND recorded_at < ?",
                                          arguments: [reading.date.addingTimeInterval(-minimumInterval), reading.date.addingTimeInterval(minimumInterval)]) ?? 0
            if minimumInterval > 0, nearby > 0 { return false }
            try db.execute(sql: "INSERT INTO volume_readings (recorded_at, volume_name, total, available) VALUES (?, ?, ?, ?)",
                           arguments: [reading.date, reading.volumeName, reading.total, reading.available])
            // A trend never needs more than about two years.
            try db.execute(sql: "DELETE FROM volume_readings WHERE recorded_at < ?", arguments: [reading.date.addingTimeInterval(-730 * 86_400)])
            return true
        }
    }

    public func readings(since date: Date) throws -> [VolumeReading] {
        try queue.read { db in
            try Row.fetchAll(db, sql: "SELECT recorded_at, volume_name, total, available FROM volume_readings WHERE recorded_at >= ? ORDER BY recorded_at",
                             arguments: [date]).map {
                VolumeReading(date: $0["recorded_at"], volumeName: $0["volume_name"], total: $0["total"], available: $0["available"])
            }
        }
    }

    public func clearReadings() throws {
        try queue.write { db in try db.execute(sql: "DELETE FROM volume_readings") }
    }

    /// Replaces any earlier scan.
    public func save(_ payload: Data, finishedAt: Date, formatVersion: Int) throws {
        try queue.write { db in
            _ = try ScanRow.deleteAll(db)
            try ScanRow(id: UUID().uuidString, finishedAt: finishedAt, storedAt: Date(), formatVersion: formatVersion, payload: payload)
                .insert(db)
        }
    }

    public func latest() throws -> StoredScan? {
        try queue.read { db in
            try ScanRow.order(Column("stored_at").desc).fetchOne(db).map {
                StoredScan(finishedAt: $0.finishedAt, storedAt: $0.storedAt, formatVersion: $0.formatVersion, payload: $0.payload)
            }
        }
    }

    public func clear() throws {
        try queue.write { db in _ = try ScanRow.deleteAll(db) }
        try queue.vacuum()
    }
}
