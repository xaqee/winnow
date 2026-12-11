import Foundation

/// When to warn about low free space. Warnings only inform; nothing is ever cleaned automatically.
public struct LowSpaceAlertPolicy: Sendable, Hashable, Codable {
    /// Warn when free space falls below this many bytes.
    public var threshold: Int64

    public init(threshold: Int64) {
        self.threshold = threshold
    }

    public static let choices: [Int64] = [5_000_000_000, 10_000_000_000, 20_000_000_000, 50_000_000_000]
    public static let standard = LowSpaceAlertPolicy(threshold: 10_000_000_000)
    /// At most one warning a day...
    public static let cooldown: TimeInterval = 86_400
    /// ...unless free space has fallen at least this much further since the last one.
    public static let furtherDrop: Int64 = 5_000_000_000

    public func shouldAlert(available: Int64, total: Int64, last: LowSpaceAlert?, now: Date = Date()) -> Bool {
        guard total > 0, available >= 0, available < threshold else { return false }
        guard let last else { return true }
        if now.timeIntervalSince(last.date) >= Self.cooldown { return true }
        return last.available - available >= Self.furtherDrop
    }
}

/// The last low-space warning, kept so warnings are not repeated.
public struct LowSpaceAlert: Sendable, Hashable, Codable {
    public let date: Date
    public let available: Int64

    public init(date: Date, available: Int64) {
        self.date = date
        self.available = available
    }
}

/// How often to suggest a new scan. A reminder only opens the app; it never scans or cleans by itself.
public enum ScanReminderInterval: String, Sendable, Hashable, Codable, CaseIterable {
    case off, weekly, monthly

    public var days: Int? {
        switch self {
        case .off: nil
        case .weekly: 7
        case .monthly: 30
        }
    }

    public var title: String {
        switch self {
        case .off: "Never"
        case .weekly: String(localized: "Every week")
        case .monthly: String(localized: "Every month")
        }
    }

    /// Whether the last scan is older than the interval.
    public func isOverdue(lastScan: Date?, now: Date = Date()) -> Bool {
        guard let days, let lastScan else { return false }
        return now.timeIntervalSince(lastScan) >= Double(days) * 86_400
    }

    /// Whether to send a reminder now: overdue, and no reminder yet since the last scan or for a
    /// whole interval. Missed times are not caught up; one reminder covers them.
    public func shouldRemind(lastScan: Date?, lastReminder: Date?, now: Date = Date()) -> Bool {
        guard let days, isOverdue(lastScan: lastScan, now: now), let lastScan else { return false }
        guard let lastReminder, lastReminder > lastScan else { return true }
        return now.timeIntervalSince(lastReminder) >= Double(days) * 86_400
    }
}

/// One measurement of a volume's free space, for the storage trend.
public struct VolumeReading: Sendable, Hashable, Codable, Identifiable {
    public let date: Date
    public let volumeName: String
    public let total: Int64
    public let available: Int64

    public init(date: Date, volumeName: String, total: Int64, available: Int64) {
        self.date = date
        self.volumeName = volumeName
        self.total = total
        self.available = available
    }

    public var id: Date { date }
    public var used: Int64 { max(0, total - available) }
}

/// How long cleanup history is kept. Cleanups with anything still in Trash are always kept.
public enum HistoryRetention: Int, Sendable, Hashable, Codable, CaseIterable {
    case month = 30, quarter = 90, halfYear = 180, year = 365, forever = 0

    public static let standard = HistoryRetention.quarter

    public var title: String {
        switch self {
        case .month: "30 days"
        case .quarter: "90 days"
        case .halfYear: "6 months"
        case .year: "1 year"
        case .forever: "Forever"
        }
    }
}
