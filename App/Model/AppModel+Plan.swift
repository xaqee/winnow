import CleanupExecution
import CleanupPlanning
import CleanupRules
import Domain
import FileAccess
import Foundation
import NativeIntegration

struct PlanGroup: Identifiable {
    let section: PlanSection
    let items: [PlanItem]
    let size: Int64
    var id: PlanSection { section }
}

struct HistoryItem: Identifiable {
    let id: String
    let title: String
    let records: [ActionRecord]
    var size: Int64 { records.reduce(0) { $0 + $1.logicalSize } }
    var canRestore: Bool { records.contains { $0.state == .moved } }
    var location: String { records.count == 1 ? Fmt.parent(records[0].originalPath) : Fmt.count("^[\(records.count) item](inflect: true)") }

    var status: (text: String, style: Pill.Style) {
        let states = Set(records.map(\.state))
        if states == [.restored] { return (String(localized: "Restored"), .ok) }
        if states.contains(.moved) { return (states.count == 1 ? String(localized: "In Trash") : String(localized: "Partly in Trash"), .accent) }
        if states.contains(.ambiguous) { return (String(localized: "Check Trash"), .warn) }
        if states.isSubset(of: [.gone, .restored]) { return (states.contains(.restored) ? String(localized: "Partly restored") : String(localized: "Trash emptied"), .neutral) }
        if states.contains(.failed) { return (String(localized: "Not moved"), .warn) }
        return (String(localized: "Skipped"), .neutral)
    }
}

struct HistoryGroup: Identifiable {
    let id: UUID
    let date: Date
    let items: [HistoryItem]
    var summary: String {
        let moved = items.flatMap(\.records).filter { $0.state != .failed && $0.state != .skipped && $0.state != .prepared }
        return String(localized: "\(Fmt.count("^[\(items.count) item](inflect: true)")) · \(Fmt.bytes(moved.reduce(0) { $0 + $1.logicalSize }))")
    }
}

extension AppModel {
    // MARK: Plan items

    func duplicateItemID(_ group: DuplicateGroup, _ copy: FileRecord) -> String { "dup:\(group.id):\(copy.path)" }
    func nearItemID(_ pair: NearDuplicatePair) -> String { "near:\(pair.id)" }
    func cacheItemID(_ finding: CacheFinding) -> String { "cache:\(finding.id)" }
    func fileItemID(_ file: FileRecord) -> String { "file:\(file.path)" }

    func target(_ file: FileRecord) -> PlanTarget {
        PlanTarget(path: file.path, snapshot: file.snapshot, scopeRoot: file.rootPath)
    }

    func duplicateItem(_ group: DuplicateGroup, copy: FileRecord, keeper: String) -> PlanItem {
        let keeperRecord = group.copies.first { $0.path == keeper } ?? group.copies[0]
        return PlanItem(id: duplicateItemID(group, copy), section: .duplicates, title: copy.name, subtitle: Fmt.path(copy.path),
                        targets: [target(copy)], reason: .exactDuplicate(groupID: group.id, keeper: target(keeperRecord)))
    }

    func nearItem(_ pair: NearDuplicatePair, trash: FileRecord, keep: FileRecord) -> PlanItem {
        PlanItem(id: nearItemID(pair), section: .similar, title: trash.name, subtitle: Fmt.path(trash.path), targets: [target(trash)],
                 reason: .nearDuplicate(pairID: pair.id, relationship: pair.relationship, otherPath: keep.path))
    }

    func cacheItem(_ finding: CacheFinding) -> PlanItem {
        PlanItem(
            id: cacheItemID(finding), section: finding.rule.category == .developer ? .developer : .caches, title: finding.title,
            subtitle: Fmt.path(finding.location),
            targets: finding.members.map {
                PlanTarget(path: $0.path, snapshot: $0.snapshot, scopeRoot: $0.allowedRoot, ruleRoot: $0.allowedRoot, contentSize: $0.logicalSize)
            },
            reason: .cacheRule(ruleID: finding.rule.id, ruleVersion: finding.rule.version, ownerBundleIDs: finding.rule.ownerBundleIDs,
                               ownerName: finding.rule.ownerName, requiresOwnerClosed: finding.rule.requiresOwnerClosed)
        )
    }

    func fileItem(_ file: FileRecord) -> PlanItem {
        PlanItem(id: fileItemID(file), section: .largeFiles, title: file.name, subtitle: Fmt.path(file.path), targets: [target(file)],
                 reason: .reviewedFile)
    }

    // MARK: Plan membership

    func isInPlan(_ id: String) -> Bool { plan.contains { $0.id == id } }

    func addToPlan(_ item: PlanItem) {
        guard !isInPlan(item.id) else { return }
        plan.append(item)
    }

    func removeFromPlan(_ id: String) {
        plan.removeAll { $0.id == id }
        if id.hasPrefix("near:") { nearDecisions[String(id.dropFirst(5))] = .keepBoth }
    }

    func setInPlan(_ item: PlanItem, _ included: Bool) {
        included ? addToPlan(item) : removeFromPlan(item.id)
    }

    /// Logical bytes of unique objects in the plan.
    var planSize: Int64 {
        var seen = Set<String>()
        var total: Int64 = 0
        for target in plan.flatMap(\.targets) where seen.insert(target.path).inserted {
            total += target.contentSize
        }
        return total
    }

    var planGroups: [PlanGroup] {
        PlanSection.allCases.compactMap { section in
            let items = plan.filter { $0.section == section }
            guard !items.isEmpty else { return nil }
            return PlanGroup(section: section, items: items, size: items.reduce(0) { $0 + $1.logicalSize })
        }
    }

    /// Items whose owning app is open right now; the executor will skip them.
    var blockedOwners: [(name: String, bundleIDs: [String])] {
        var result: [(String, [String])] = []
        for item in plan {
            guard let owner = item.owner, isRunning(owner.bundleIDs), !result.contains(where: { $0.0 == owner.name }) else { continue }
            result.append((owner.name, owner.bundleIDs))
        }
        return result
    }

    var movablePlanCount: Int {
        plan.filter { item in item.owner.map { !isRunning($0.bundleIDs) } ?? true }.count
    }

    var trashWaitingSize: Int64 { history.filter { $0.state == .moved }.reduce(0) { $0 + $1.logicalSize } }

    var estimatedFreeAfter: Int64 { volume.availableCapacity + planSize + trashWaitingSize }

    // MARK: Execution

    func openPlan() {
        refreshRunningApps()
        guard !plan.isEmpty else { return }
        sheet = .plan
    }

    func runPlan() {
        guard !executing, !plan.isEmpty, services.journalProblem == nil else { return }
        refreshRunningApps()
        let built = PlanBuilder(ruleCatalogVersion: RuleCatalog.version).build(plan)
        executing = true
        let executor = services.executor
        Task {
            let report = await executor.execute(built)
            await reloadHistory()
            applyHistoryRetention()
            let movedPaths = Set(history.filter { $0.planID == report.planID && $0.state == .moved }.map(\.originalPath))
            removedPaths.formUnion(movedPaths)
            for item in plan where item.targets.allSatisfy({ movedPaths.contains($0.path) }) {
                completedItemIDs.insert(item.id)
            }
            let conflicted = Set(report.conflicts.map(\.itemID))
            plan.removeAll { completedItemIDs.contains($0.id) || conflicted.contains($0.id) }
            // Duplicate items whose keeper just moved would now point at a missing survivor.
            plan.removeAll { item in
                if case let .exactDuplicate(_, keeper) = item.reason { return movedPaths.contains(keeper.path) }
                return false
            }
            executing = false
            lastReport = report
            refreshVolume()
            recordReading(force: true)
            if built.items.contains(where: { $0.section == .apps }) { loadApps() }
            sheet = .result
        }
    }

    // MARK: History

    func reloadHistory() async {
        history = await services.executor.reconcile()
    }

    var historyGroups: [HistoryGroup] {
        let byPlan = Dictionary(grouping: history, by: \.planID)
        return byPlan.map { planID, records in
            let byItem = Dictionary(grouping: records, by: \.itemID)
            let items = byItem.map { itemID, records in
                HistoryItem(id: planID.uuidString + itemID, title: records[0].itemTitle, records: records.sorted { $0.originalPath < $1.originalPath })
            }.sorted { $0.size > $1.size }
            return HistoryGroup(id: planID, date: records.map(\.createdAt).min() ?? Date(), items: items)
        }.sorted { $0.date > $1.date }
    }

    func restore(_ item: HistoryItem) {
        let executor = services.executor
        Task {
            var restored: [String] = []
            var needsFolder: [ActionRecord] = []
            var needsFinder: [String] = []
            var problems: [String] = []
            for record in item.records where record.state == .moved {
                switch await executor.restore(record) {
                case let .restored(path): restored.append(path)
                case .destinationOccupied, .parentMissing: needsFolder.append(record)
                case .needsFinder: if let path = record.trashPath { needsFinder.append(path) }
                case .notInTrash: problems.append(String(localized: "\(record.name) is no longer in Trash."))
                case let .failed(message): problems.append(message)
                }
            }
            if !needsFolder.isEmpty {
                let names = needsFolder.count == 1 ? needsFolder[0].name : Fmt.count("^[\(needsFolder.count) item](inflect: true)")
                if let folder = Finder.chooseFolders(message: String(localized: "The original place for \(names) is taken or missing. Choose where to put it. Nothing will be replaced."),
                                                     allowsMultiple: false).first {
                    for record in needsFolder {
                        if case let .restored(path) = await executor.restore(record, into: folder.path) { restored.append(path) }
                    }
                }
            }
            if !needsFinder.isEmpty {
                Finder.reveal(needsFinder)
                showToast(String(localized: "macOS did not allow access to Trash. Use Put Back in Finder."))
            } else if let problem = problems.first {
                showToast(problem)
            } else if !restored.isEmpty {
                showToast(String(localized: "Restored \(restored.count == 1 ? PathPolicy.lastComponent(restored[0]) : Fmt.count("^[\(restored.count) item](inflect: true)"))"))
            }
            await reloadHistory()
            let back = Set(history.filter { $0.state == .restored }.map(\.originalPath)).intersection(restored)
            removedPaths.subtract(back)
            completedItemIDs = completedItemIDs.filter { id in
                !item.records.contains { $0.itemID == id && back.contains($0.originalPath) }
            }
            refreshVolume()
        }
    }
}
