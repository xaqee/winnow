import AppKit
import Domain
import FileAccess
import Foundation
import NativeIntegration
import Persistence

extension Preferences {
    var lowSpaceAlerts: Bool {
        get { defaults.bool(forKey: "lowSpaceAlerts") }
        nonmutating set { defaults.set(newValue, forKey: "lowSpaceAlerts") }
    }

    var lowSpaceThreshold: Int64 {
        get { (defaults.object(forKey: "lowSpaceThreshold") as? NSNumber)?.int64Value ?? LowSpaceAlertPolicy.standard.threshold }
        nonmutating set { defaults.set(NSNumber(value: newValue), forKey: "lowSpaceThreshold") }
    }

    var lastLowSpaceAlert: LowSpaceAlert? {
        get { defaults.data(forKey: "lastLowSpaceAlert").flatMap { try? JSONDecoder().decode(LowSpaceAlert.self, from: $0) } }
        nonmutating set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "lastLowSpaceAlert") }
    }

    var reminderInterval: ScanReminderInterval {
        get { ScanReminderInterval(rawValue: defaults.string(forKey: "reminderInterval") ?? "") ?? .off }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "reminderInterval") }
    }

    var lastReminder: Date? {
        get { defaults.object(forKey: "lastReminder") as? Date }
        nonmutating set { defaults.set(newValue, forKey: "lastReminder") }
    }

    var historyRetention: HistoryRetention {
        get { (defaults.object(forKey: "historyRetentionDays") as? Int).flatMap(HistoryRetention.init) ?? .standard }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "historyRetentionDays") }
    }
}

extension AppModel {
    // MARK: Background checks

    /// Low-frequency checks while ClearSpace runs: a volume reading, low space and scan reminders.
    /// Nothing here scans or cleans; a reminder only opens the app.
    func startBackgroundChecks() {
        monitorTask?.cancel()
        // Holds the model only while a check runs, and ends once the model is gone.
        monitorTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            while !Task.isCancelled {
                guard await self?.runBackgroundChecks() != nil else { return }
                try? await Task.sleep(for: .seconds(15 * 60))
            }
        }
    }

    func runBackgroundChecks() async {
        refreshVolume()
        recordReading()
        await checkLowSpace()
        await checkReminder()
    }

    func checkLowSpace() async {
        guard lowSpaceAlerts else { return }
        let prefs = Preferences()
        let policy = LowSpaceAlertPolicy(threshold: lowSpaceThreshold)
        guard policy.shouldAlert(available: volume.availableCapacity, total: volume.totalCapacity, last: prefs.lastLowSpaceAlert) else { return }
        prefs.lastLowSpaceAlert = LowSpaceAlert(date: Date(), available: volume.availableCapacity)
        await Notifier.post(id: "low-space", title: String(localized: "\(volume.name) is almost full"),
                            body: String(localized: "Only \(Fmt.bytes(volume.availableCapacity)) is free. Open Mac Cleaner to see what you could review. Nothing is removed for you."))
    }

    func checkReminder() async {
        let prefs = Preferences()
        guard reminderInterval.shouldRemind(lastScan: lastScan, lastReminder: prefs.lastReminder), let lastScan else { return }
        prefs.lastReminder = Date()
        await Notifier.post(id: "scan-reminder", title: String(localized: "Time for a storage check"),
                            body: String(localized: "Your last scan was \(Fmt.relative(lastScan)). Open Mac Cleaner to refresh it."))
    }

    var scanIsOverdue: Bool { reminderInterval.isOverdue(lastScan: lastScan) }

    func askForNotifications() {
        Task {
            let allowed = await Notifier.requestAuthorization()
            notificationsDenied = !allowed
        }
    }

    /// A notification was clicked: bring the window forward on the Overview.
    func handleNotification(_ kind: String?) {
        openMainWindow?()
        NSApp.activate()
        if stage == .main { go(.overview) }
    }

    // MARK: Launch at login

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItem.set(enabled)
        } catch {
            showToast(enabled ? String(localized: "macOS did not allow Mac Cleaner to open at login.") : String(localized: "Could not turn off opening at login."))
        }
        loginItemState = LoginItem.state
    }

    // MARK: Storage trend

    /// Takes a reading at most every few hours (or right away after a cleanup) and reloads the trend.
    func recordReading(force: Bool = false) {
        guard let store = services.scanIndex, volume.totalCapacity > 0 else { return }
        let reading = VolumeReading(date: Date(), volumeName: volume.name, total: volume.totalCapacity, available: volume.availableCapacity)
        if (try? store.record(reading, minimumInterval: force ? 600 : 3 * 3_600)) == true { loadReadings() }
    }

    func loadReadings() {
        readings = (try? services.scanIndex?.readings(since: Date().addingTimeInterval(-400 * 86_400))) ?? []
    }

    var trendReadings: [VolumeReading] {
        let cutoff = Date().addingTimeInterval(-Double(trendDays) * 86_400)
        return readings.filter { $0.date >= cutoff && $0.volumeName == volume.name }
    }

    func clearReadings() {
        try? services.scanIndex?.clearReadings()
        readings = []
    }

    // MARK: History retention

    func applyHistoryRetention() {
        guard historyRetention != .forever, let journal = services.journal as? JournalStore,
              let removed = try? journal.prune(olderThan: historyRetention.rawValue), removed > 0 else { return }
        Task { await reloadHistory() }
    }
}
