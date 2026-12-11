import CleanupRules
import Domain
import Foundation
import ScanEngine
import SwiftUI

struct AreaSummary: Identifiable {
    let area: ReviewArea
    let title: String
    let icon: String
    let size: Int64
    let note: String
    let status: String
    let statusStyle: Pill.Style
    let why: String
    let isAvailable: Bool
    var id: ReviewArea { area }
}

struct CategoryCount {
    let count: Int
    let size: Int64
}

extension AppModel {
    // MARK: Live findings (minus anything already moved)

    var duplicateGroups: [DuplicateGroup] {
        guard let core else { return [] }
        return core.duplicates.compactMap { group in
            let copies = group.copies.filter { !removedPaths.contains($0.path) }
            guard copies.count > 1 else { return nil }
            if copies.count == group.copies.count { return group }
            let keeper = copies.contains { $0.path == group.suggestedKeeper } ? group.suggestedKeeper : copies[0].path
            return DuplicateGroup(id: group.id, contentHash: group.contentHash, eachSize: group.eachSize, copies: copies,
                                  suggestedKeeper: keeper, warnings: group.warnings, verifiedAt: group.verifiedAt)
        }
    }

    var nearPairs: [NearDuplicatePair] {
        (content?.nearDuplicates ?? []).filter { !removedPaths.contains($0.a.path) && !removedPaths.contains($0.b.path) }
    }

    var cacheFindings: [CacheFinding] {
        (core?.cacheFindings ?? []).filter { !completedItemIDs.contains("cache:" + $0.id) }
    }

    var largeFiles: [FileRecord] { largeMatches.filter { !removedPaths.contains($0.path) } }
    var downloadFiles: [FileRecord] { (core?.downloads ?? []).filter { !removedPaths.contains($0.path) } }

    /// Shown for reference on the Overview. Size alone never puts a file in the plan.
    var largestFiles: [FileRecord] {
        Array(largestFileCandidates.filter { !removedPaths.contains($0.path) }.prefix(6))
    }

    /// The `limit` files using the most space on disk, in one pass rather than a full sort.
    static func largest(_ files: [FileRecord], limit: Int) -> [FileRecord] {
        var top: [FileRecord] = []
        for file in files {
            let size = file.snapshot.allocatedSize
            guard size > 0, top.count < limit || size > top[top.count - 1].snapshot.allocatedSize else { continue }
            top.insert(file, at: top.firstIndex { $0.snapshot.allocatedSize < size } ?? top.count)
            if top.count > limit { top.removeLast() }
        }
        return top
    }

    var predictions: [CategoryPrediction] {
        let all = content?.categories ?? core?.categories ?? []
        return all.filter { !removedPaths.contains($0.file.path) }
    }

    var categoriesUseContents: Bool { content != nil }

    // MARK: Identical copies

    func keeper(for group: DuplicateGroup) -> String {
        if let chosen = keepers[group.id], group.copies.contains(where: { $0.path == chosen }) { return chosen }
        return group.suggestedKeeper
    }

    var currentGroup: DuplicateGroup? {
        let groups = duplicateGroups
        return groups.first { $0.id == currentGroupID } ?? groups.first
    }

    func openGroup(_ id: String) {
        currentGroupID = id
        guard let group = duplicateGroups.first(where: { $0.id == id }), !seenGroups.contains(id) else { return }
        seenGroups.insert(id)
        // Reviewing a clean, verified group proposes its extra copies; the user can untick any.
        let keeper = keeper(for: group)
        for copy in group.proposedExtras(keeper: keeper) where !isInPlan(duplicateItemID(group, copy)) {
            addToPlan(duplicateItem(group, copy: copy, keeper: keeper))
        }
    }

    func chooseKeeper(_ path: String, in group: DuplicateGroup) {
        let previous = keeper(for: group)
        var toTrash = Set(group.copies.filter { isInPlan(duplicateItemID(group, $0)) }.map(\.path))
        // Swapping roles: the old keeper takes over the new keeper's previous selection.
        if toTrash.remove(path) != nil { toTrash.insert(previous) }
        keepers[group.id] = path
        for copy in group.copies { removeFromPlan(duplicateItemID(group, copy)) }
        for copy in group.copies where copy.path != path && toTrash.contains(copy.path) {
            addToPlan(duplicateItem(group, copy: copy, keeper: path))
        }
    }

    func setCopy(_ copy: FileRecord, in group: DuplicateGroup, toTrash: Bool) {
        let id = duplicateItemID(group, copy)
        if toTrash {
            guard copy.path != keeper(for: group) else { return }
            addToPlan(duplicateItem(group, copy: copy, keeper: keeper(for: group)))
        } else {
            removeFromPlan(id)
        }
    }

    func advanceGroup(by offset: Int) {
        let groups = duplicateGroups
        guard let current = currentGroup, let index = groups.firstIndex(where: { $0.id == current.id }) else { return }
        seenGroups.insert(current.id)
        let next = index + offset
        if next >= groups.count {
            finishReview(.duplicates)
        } else if next >= 0 {
            openGroup(groups[next].id)
        }
    }

    // MARK: Similar files

    var currentPair: NearDuplicatePair? {
        let pairs = nearPairs
        return pairs.first { $0.id == currentPairID } ?? pairs.first
    }

    func openPair(_ id: String) {
        currentPairID = id
        seenPairs.insert(id)
    }

    func decision(for pair: NearDuplicatePair) -> NearDecision {
        nearDecisions[pair.id] ?? .keepBoth
    }

    /// Similar files are never preselected. Only an explicit choice adds one to the plan.
    func decide(_ decision: NearDecision, for pair: NearDuplicatePair) {
        plan.removeAll { $0.id == nearItemID(pair) }
        nearDecisions[pair.id] = decision
        switch decision {
        case .keepBoth: break
        case .trashA: addToPlan(nearItem(pair, trash: pair.a, keep: pair.b))
        case .trashB: addToPlan(nearItem(pair, trash: pair.b, keep: pair.a))
        }
    }

    func advancePair(by offset: Int) {
        let pairs = nearPairs
        guard let current = currentPair, let index = pairs.firstIndex(where: { $0.id == current.id }) else { return }
        seenPairs.insert(current.id)
        let next = index + offset
        if next >= pairs.count {
            finishReview(.similar)
        } else if next >= 0 {
            openPair(pairs[next].id)
        }
    }

    // MARK: Smart Categories

    func decisionKey(_ prediction: CategoryPrediction) -> String { prediction.category.rawValue + "|" + prediction.file.path }

    var categoryCounts: [CategoryID: CategoryCount] {
        var counts: [CategoryID: (Int, Int64)] = [:]
        for prediction in predictions where categoryDecisions[decisionKey(prediction)] != .rejected {
            counts[prediction.category, default: (0, 0)].0 += 1
            counts[prediction.category, default: (0, 0)].1 += prediction.file.size
        }
        return counts.mapValues { CategoryCount(count: $0.0, size: $0.1) }
    }

    func files(in category: CategoryID) -> [CategoryPrediction] {
        let matches = predictions.filter { $0.category == category && matchesSearch($0.file.path) }
        let sorted: [CategoryPrediction]
        switch categorySort {
        case .size:
            // Unconfirmed labels first, so they get looked at.
            sorted = matches.sorted { ($0.band == .certain ? 1 : 0, $1.file.size) < ($1.band == .certain ? 1 : 0, $0.file.size) }
        case .name:
            sorted = matches.sorted { $0.file.name.localizedStandardCompare($1.file.name) == .orderedAscending }
        case .date:
            sorted = matches.sorted { $0.file.snapshot.modified > $1.file.snapshot.modified }
        }
        return Array(sorted.prefix(300))
    }

    func setCategoryDecision(_ decision: CategoryDecision?, for prediction: CategoryPrediction) {
        let key = decisionKey(prediction)
        categoryDecisions[key] = decision
        try? services.overrides?.set(decision, path: prediction.file.path, category: prediction.category,
                                     taxonomyVersion: prediction.modelRevision)
    }

    /// Unique bytes across categories. Labels overlap, so per-category totals are not summed.
    var categorizedSize: Int64 {
        var seen = Set<String>()
        var total: Int64 = 0
        for prediction in predictions where categoryDecisions[decisionKey(prediction)] != .rejected && seen.insert(prediction.file.path).inserted {
            total += prediction.file.size
        }
        return total
    }

    var pendingCategoryConfirmations: Int {
        predictions.filter { $0.needsConfirmation && categoryDecisions[decisionKey($0)] == nil }.count
    }

    // MARK: Caches

    func findings(for segment: CacheSegment) -> [CacheFinding] {
        cacheFindings.filter {
            switch segment {
            case .appCaches: $0.rule.category != .developer && $0.rule.category != .systemCache
            case .system: $0.rule.category == .systemCache
            case .developer: $0.rule.category == .developer
            }
        }
            .sorted { ($0.isSelectable ? 0 : 1, -$0.allocatedSize) < ($1.isSelectable ? 0 : 1, -$1.allocatedSize) }
    }

    var selectableCacheSize: Int64 { cacheFindings.filter(\.isSelectable).reduce(0) { $0 + $1.allocatedSize } }

    // MARK: Review flow

    func finishReview(_ area: ReviewArea) {
        reviewed.insert(area)
        screen = .overview
        showToast(String(localized: "\(summary(for: area).title) reviewed"))
    }

    func go(_ screen: Screen) {
        self.screen = screen
        switch screen {
        case .duplicates:
            if let group = currentGroup { openGroup(group.id) }
        case .similar:
            if let pair = currentPair { openPair(pair.id) }
        default:
            // History reloads from its own view task, however it is opened.
            break
        }
    }

    var reviewProgress: (done: Int, total: Int) {
        let available = ReviewArea.allCases.filter { summary(for: $0).isAvailable }
        return (available.filter(reviewed.contains).count, available.count)
    }

    var recommendedArea: AreaSummary? {
        ReviewArea.allCases.map(summary(for:)).first { $0.isAvailable && !reviewed.contains($0.area) && $0.size > 0 && $0.area != .categories }
    }

    func summary(for area: ReviewArea) -> AreaSummary {
        let inPlan = plan.filter { item in
            switch area {
            case .duplicates: item.section == .duplicates
            case .similar: item.section == .similar
            case .caches: item.section == .caches || item.section == .developer
            case .largeFiles: item.section == .largeFiles
            case .categories: false
            }
        }.count
        let isReviewed = reviewed.contains(area)
        func status(available: Bool, empty: Bool) -> (String, Pill.Style) {
            if !available { return (String(localized: "Off"), .neutral) }
            if empty { return (String(localized: "Nothing found"), .neutral) }
            if inPlan > 0 { return (String(localized: "\(inPlan) in plan"), .accent) }
            return isReviewed ? (String(localized: "Reviewed"), .ok) : (String(localized: "Not reviewed"), .neutral)
        }

        switch area {
        case .duplicates:
            let groups = duplicateGroups
            let (text, style) = status(available: true, empty: groups.isEmpty)
            return AreaSummary(area: area, title: String(localized: "Identical copies"), icon: Icon.duplicates,
                               size: groups.reduce(0) { $0 + $1.reclaimableSize },
                               note: groups.isEmpty ? String(localized: "No files with identical contents.") : String(localized: "\(Fmt.count("^[\(groups.count) group](inflect: true)")), checked byte for byte. One copy always stays."),
                               status: text, statusStyle: style,
                               why: String(localized: "The safest place to start: every byte was compared and one copy always stays."), isAvailable: true)
        case .caches:
            let size = selectableCacheSize
            let available = core.map { _ in scan.includesCaches } ?? false
            let (text, style) = status(available: available, empty: cacheFindings.isEmpty)
            return AreaSummary(area: area, title: String(localized: "Caches and developer files"), icon: Icon.caches, size: size,
                               note: available ? String(localized: "Apps and Xcode rebuild these when needed, at the cost of time or downloads.") : String(localized: "Not included in this scan."),
                               status: text, statusStyle: style,
                               why: String(localized: "Apps rebuild these on demand, so removing them is a storage choice, not a repair."), isAvailable: available)
        case .largeFiles:
            let files = largeFiles
            let (text, style) = status(available: true, empty: files.isEmpty && downloadFiles.isEmpty)
            return AreaSummary(area: area, title: String(localized: "Large and old files"), icon: Icon.large,
                               size: files.reduce(0) { $0 + $1.size },
                               note: String(localized: "\(Fmt.count("^[\(files.count) file](inflect: true)")) \(largeCriteria.summary), plus installers and archives in Downloads: \(downloadFiles.count)."),
                               status: text, statusStyle: style,
                               why: String(localized: "Big files you may have forgotten. Age alone does not mean a file is unused."), isAvailable: true)
        case .similar:
            let available = scan.contentEnabled
            let pairs = nearPairs
            let actionable = pairs.filter(\.isActionable)
            if available, isContentAnalyzing {
                return AreaSummary(area: area, title: String(localized: "Similar files"), icon: Icon.similar, size: 0,
                                   note: String(localized: "Comparing pictures, documents and videos on this Mac…"), status: String(localized: "Analyzing \(Int(contentFraction * 100))%"),
                                   statusStyle: .accent, why: "", isAvailable: true)
            }
            let (text, style) = status(available: available, empty: pairs.isEmpty)
            return AreaSummary(area: area, title: String(localized: "Similar files"), icon: Icon.similar,
                               size: actionable.reduce(0) { $0 + $1.potentialSize },
                               note: available ? String(localized: "\(Fmt.count("^[\(actionable.count) pair](inflect: true)")) to compare. Never selected for you.") : String(localized: "Turn on content understanding to find look-alikes."),
                               status: text, statusStyle: style,
                               why: String(localized: "Edited, resized or re-saved copies. Compare each pair before choosing."), isAvailable: available)
        case .categories:
            let pending = pendingCategoryConfirmations
            let empty = predictions.isEmpty
            let (text, style): (String, Pill.Style) = empty ? (String(localized: "Nothing found"), .neutral)
                : (isContentAnalyzing ? (String(localized: "Analyzing"), .accent) : (pending > 0 ? (String(localized: "\(pending) to confirm"), .neutral) : (String(localized: "Sorted"), .ok)))
            return AreaSummary(area: area, title: String(localized: "Smart Categories"), icon: Icon.categories, size: categorizedSize,
                               note: String(localized: "Screenshots, receipts, installers and more. Labels only, never a reason to delete."),
                               status: text, statusStyle: style, why: "", isAvailable: true)
        }
    }

    // MARK: Explorer

    func buildExplorerRoot() {
        guard let core else { return }
        var children = core.roots.map(\.tree).filter { $0.kind != .unreadable || $0.allocatedSize > 0 }
        let bootRoots = core.roots.filter { $0.coverage.volumeName == core.volume.name }
        let scanned = bootRoots.reduce(Int64(0)) { $0 + $1.coverage.allocatedBytes }
        let outside = core.volume.usedCapacity - scanned
        if outside > 0 {
            children.append(TreeNode(id: "#outside", name: String(localized: "Not scanned"), path: nil, kind: .outsideScan, logicalSize: outside,
                                     allocatedSize: outside, fileCount: 0, modified: nil, unreadableCount: 0, children: []))
        }
        children.sort { $0.allocatedSize > $1.allocatedSize }
        let root = TreeNode(id: "#volume", name: core.volume.name, path: nil, kind: .volume,
                            logicalSize: children.reduce(0) { $0 + $1.logicalSize },
                            allocatedSize: children.reduce(0) { $0 + $1.allocatedSize },
                            fileCount: children.reduce(0) { $0 + $1.fileCount }, modified: nil, unreadableCount: 0, children: children)
        explorerStack = [root]
        explorerSelection = nil
    }

    /// Opens Disk Explorer at a scanned location (from the Overview legend).
    func explore(_ node: TreeNode) {
        guard let root = explorerStack.first else { return }
        screen = .explorer
        if node.isDrillable {
            explorerStack = [root, node]
        } else {
            explorerStack = [root]
        }
        explorerSelection = node
    }

    func drill(_ node: TreeNode) {
        if node.isDrillable {
            explorerStack.append(node)
            explorerSelection = nil
        } else {
            explorerSelection = node
        }
    }

    /// A folder's children filtered by the search and in the chosen order (the tree is stored largest first).
    func explorerChildren(of node: TreeNode) -> [TreeNode] {
        let filtered = isSearching ? node.children.filter { child in child.path.map { matchesSearch($0) } ?? matchesSearch(text: child.name) }
            : node.children
        switch explorerSort {
        case .size: return filtered
        case .name: return filtered.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .date: return filtered.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        }
    }

    func popExplorer(to depth: Int) {
        guard depth < explorerStack.count else { return }
        explorerStack = Array(explorerStack.prefix(depth + 1))
        explorerSelection = nil
    }

    /// Top-level color index for a location, shared by the Overview bar and the treemap.
    func colorIndex(forRoot id: String) -> Int {
        core?.roots.firstIndex { $0.tree.id == id } ?? 0
    }
}
