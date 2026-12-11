import Domain
import Foundation
import Persistence
import Testing
@testable import ScanEngine

@Suite("Low space and reminders")
struct MonitoringTests {
    let now = Date(timeIntervalSince1970: 2_000_000_000)

    @Test func lowSpaceWarnsOnceADayUnlessItDropsFurther() {
        let policy = LowSpaceAlertPolicy(threshold: 10_000_000_000)
        #expect(!policy.shouldAlert(available: 12_000_000_000, total: 500_000_000_000, last: nil, now: now))
        #expect(policy.shouldAlert(available: 9_000_000_000, total: 500_000_000_000, last: nil, now: now))
        let last = LowSpaceAlert(date: now.addingTimeInterval(-3_600), available: 9_000_000_000)
        #expect(!policy.shouldAlert(available: 8_000_000_000, total: 500_000_000_000, last: last, now: now))
        #expect(policy.shouldAlert(available: 3_500_000_000, total: 500_000_000_000, last: last, now: now))
        #expect(policy.shouldAlert(available: 8_000_000_000, total: 500_000_000_000, last: last, now: now.addingTimeInterval(86_400)))
        #expect(!policy.shouldAlert(available: 1, total: 0, last: nil, now: now), "an unreadable volume never warns")
    }

    @Test func remindersFollowTheLastScan() {
        let weekly = ScanReminderInterval.weekly
        let lastScan = now.addingTimeInterval(-8 * 86_400)
        #expect(weekly.isOverdue(lastScan: lastScan, now: now))
        #expect(weekly.shouldRemind(lastScan: lastScan, lastReminder: nil, now: now))
        #expect(!weekly.shouldRemind(lastScan: lastScan, lastReminder: now.addingTimeInterval(-3_600), now: now))
        #expect(weekly.shouldRemind(lastScan: lastScan, lastReminder: lastScan.addingTimeInterval(-60), now: now),
                "a reminder from before the last scan does not count")
        #expect(!ScanReminderInterval.monthly.shouldRemind(lastScan: lastScan, lastReminder: nil, now: now))
        #expect(!ScanReminderInterval.off.shouldRemind(lastScan: .distantPast, lastReminder: nil, now: now))
        #expect(!weekly.shouldRemind(lastScan: nil, lastReminder: nil, now: now), "no nagging before a first scan")
    }

    @Test func readingsAreThrottledAndOrdered() throws {
        let store = try ScanIndexStore()
        let base = Date(timeIntervalSince1970: 1_900_000_000)
        #expect(try store.record(VolumeReading(date: base, volumeName: "HD", total: 100, available: 40)))
        #expect(try !store.record(VolumeReading(date: base.addingTimeInterval(600), volumeName: "HD", total: 100, available: 39)))
        #expect(try store.record(VolumeReading(date: base.addingTimeInterval(4 * 3_600), volumeName: "HD", total: 100, available: 30)))
        let readings = try store.readings(since: base.addingTimeInterval(-1))
        #expect(readings.map(\.available) == [40, 30])
        #expect(readings[1].used == 70)
        try store.clear()
        #expect(try store.readings(since: .distantPast).count == 2, "clearing saved results keeps the trend unless asked")
        try store.clearReadings()
        #expect(try store.readings(since: .distantPast).isEmpty)
    }

    @Test func pruningKeepsCleanupsStillInTrash() throws {
        let store = try JournalStore()
        let old = Date().addingTimeInterval(-200 * 86_400)
        func plan(_ state: ActionState) throws -> UUID {
            let id = UUID()
            try store.recordPlan(PlanRecord(id: id, createdAt: old, ruleCatalogVersion: 1, policyVersion: 1, itemCount: 1, logicalSize: 1))
            try store.insert(ActionRecord(planID: id, itemID: "i", itemTitle: "t", section: .largeFiles, originalPath: "/x/\(id)",
                                          identity: FileIdentity(device: 1, inode: 1), logicalSize: 1, modified: old, reasonKind: "k",
                                          reasonDetail: "d", state: state))
            return id
        }
        let inTrash = try plan(.moved)
        let emptied = try plan(.gone)
        let restored = try plan(.restored)
        #expect(try store.prune(olderThan: 90) == 2)
        let remaining = Set(try store.plans().map(\.id))
        #expect(remaining == [inTrash])
        #expect(!remaining.contains(emptied) && !remaining.contains(restored))
        #expect(try store.actions().count == 1)
    }
}

@Suite("Export")
struct ExportTests {
    @Test func csvEscapesAndDefusesFormulas() {
        #expect(FindingsExport.cell("plain") == "plain")
        #expect(FindingsExport.cell("a,b") == "\"a,b\"")
        #expect(FindingsExport.cell("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(FindingsExport.cell("=HYPERLINK(\"x\")") == "\"'=HYPERLINK(\"\"x\"\")\"")
        #expect(FindingsExport.cell("-2") == "'-2")
        #expect(FindingsExport.cell("line\nbreak") == "\"line\nbreak\"")
    }

    @Test func pathsStayOutUnlessAskedFor() async throws {
        let fx = try Fixture()
        try fx.write("Docs/a.bin", randomData(120_000))
        try fx.write("Docs/sub/b.bin", randomData(120_000))
        let (core, _) = await runScan(scanRequest(fx, ["Docs"]))
        let source = ExportSource(core: core, content: nil, largeFiles: [], projectArtifacts: [], history: [], home: fx.root)

        let private_ = FindingsExport.rows(source, options: ExportOptions(sections: [.duplicates]))
        #expect(private_.count == 2)
        #expect(private_.allSatisfy { $0.location == "Docs" && !$0.name.contains("/") })
        #expect(!FindingsExport.csv(private_).contains(fx.root))

        let withPaths = FindingsExport.rows(source, options: ExportOptions(sections: [.duplicates], includePaths: true))
        #expect(Set(withPaths.map(\.location)) == ["~/Docs", "~/Docs/sub"])

        let json = try FindingsExport.json(withPaths, options: ExportOptions(format: .json, sections: [.duplicates], includePaths: true))
        let decoded = try JSONSerialization.jsonObject(with: json) as? [String: Any]
        #expect(decoded?["includesPaths"] as? Bool == true)
        #expect((decoded?["rows"] as? [Any])?.count == 2)
        #expect(FindingsExport.rows(source, options: ExportOptions(sections: [.history])).isEmpty)
    }
}
