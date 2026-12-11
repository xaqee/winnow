import Domain
import FileAccess
import Foundation
import Persistence
import ScanEngine

extension AppModel {
    // MARK: Saved results

    /// Reopens the last scan. Every saved file is checked against the disk first; anything that
    /// changed leaves the lists and its location is offered for a refresh.
    func restoreSavedScan() {
        guard core == nil, session == nil, let store = services.scanIndex else { return }
        restoringSavedScan = true
        Task {
            let loaded = await Task.detached(priority: .userInitiated) { () -> (ScanSnapshot, Set<String>)? in
                guard let stored = try? store.latest() else { return nil }
                guard stored.formatVersion == ScanSnapshot.formatVersion, let snapshot = try? ScanSnapshot.unarchive(stored.payload) else {
                    // Unreadable or from another version: it is only a cache, so start over.
                    try? store.clear()
                    return nil
                }
                return snapshot.revalidated()
            }.value
            restoringSavedScan = false
            guard let (snapshot, changed) = loaded, core == nil, session == nil, stage == .main else { return }
            apply(snapshot, changedRoots: changed)
        }
    }

    private func apply(_ snapshot: ScanSnapshot, changedRoots: Set<String>) {
        let settings = snapshot.settings
        scanSettings = settings
        changeCursor = snapshot.cursor
        changeSummary = snapshot.changes
        core = snapshot.core
        content = snapshot.content
        volume = VolumeReader.bootVolume()
        resultsAreSaved = true
        lastScan = snapshot.core.finishedAt

        var stale = changedRoots
        let rootPaths = snapshot.core.roots.compactMap(\.tree.path)
        // Without the history of this volume, changes made while ClearSpace was closed are unknown.
        for root in rootPaths where snapshot.cursor?.volumes[root] != ChangeMonitor.volumeUUID(forPath: root) {
            stale.insert(root)
        }
        // Content analysis never finished last time: offer to finish it.
        if settings.contentAnalysis && snapshot.content == nil { stale.formUnion(rootPaths) }
        staleRoots = stale

        scan = ScanUIState()
        scan.coreFinished = true
        scan.fraction = 1
        scan.finishedAt = snapshot.core.finishedAt
        scan.includesCaches = settings.includeAppCaches
        scan.contentEnabled = settings.contentAnalysis
        scan.roots = snapshot.core.roots.map(\.coverage)
        largestFileCandidates = Self.largest(snapshot.core.files, limit: 30)
        recomputeLargeFiles()
        findProjectArtifacts()
        computeManagedStorage()
        buildExplorerRoot()
        currentGroupID = duplicateGroups.first?.id
        currentPairID = nearPairs.first?.id

        if settings.includeAppCaches { remeasureCaches(settings) }
        startMonitoring(since: snapshot.cursor?.eventID)
    }

    /// Cache contents change too often to keep, so they are measured again after reopening.
    private func remeasureCaches(_ settings: ScanSettings) {
        let request = scanRequest(settings)
        let cancel = CancellationFlag()
        cacheMeasureCancel?.cancel()
        cacheMeasureCancel = cancel
        Task {
            let findings = await ScanSession.measureCaches(request, cancel: cancel)
            guard !cancel.isCancelled, let current = core, session == nil else { return }
            cacheMeasureCancel = nil
            core = current.replacingCacheFindings(findings)
            refreshRunningApps()
        }
    }

    func scanRequest(_ settings: ScanSettings) -> ScanRequest {
        ScanRequest(locations: settings.locations, includeAppCaches: settings.includeAppCaches, contentAnalysis: settings.contentAnalysis,
                    policy: services.policy(), downloadsPath: settings.downloadsPath, installedApps: services.installedApps,
                    largeFileCriteria: largeCriteria)
    }

    /// Saves in the background. Saves run one after another, so the newest results win.
    func saveSnapshot() {
        guard let core, let settings = scanSettings, let store = services.scanIndex else { return }
        let snapshot = ScanSnapshot(settings: settings, core: core, content: content, cursor: changeCursor, changes: changeSummary)
        let previous = saveTask
        saveTask = Task.detached(priority: .utility) {
            await previous?.value
            guard let data = try? snapshot.archived() else { return }
            try? store.save(data, finishedAt: snapshot.core.finishedAt, formatVersion: ScanSnapshot.formatVersion)
        }
    }

    func clearSavedResults() {
        let store = services.scanIndex
        let previous = saveTask
        saveTask = Task.detached(priority: .utility) {
            await previous?.value
            try? store?.clear()
        }
        resultsAreSaved = false
        showToast(String(localized: "Saved scan results cleared. Current results stay until you quit."))
    }

    static func cursor(for locations: [ScanLocation]) -> ChangeCursor {
        var volumes: [String: String] = [:]
        for location in locations {
            let path = FileStat.canonicalPath(location.path) ?? location.path
            volumes[path] = ChangeMonitor.volumeUUID(forPath: path)
        }
        return ChangeCursor(eventID: ChangeMonitor.currentEventID, volumes: volumes)
    }

    // MARK: What changed

    func compareWithPreviousScan(_ result: CoreScanResult) {
        guard let base = comparisonBase else { return }
        comparisonBase = nil
        let trees = result.roots.map(\.tree)
        Task {
            let summary = await Task.detached(priority: .utility) {
                ScanComparison.compare(previous: base.trees, current: trees, previousScan: base.date)
            }.value
            guard core?.finishedAt == result.finishedAt else { return }
            changeSummary = summary.comparedLocations > 0 ? summary : nil
            saveSnapshot()
        }
    }

    // MARK: Watching for changes

    func startMonitoring(since eventID: UInt64?) {
        stopMonitoring()
        guard let core else { return }
        let roots = core.roots.compactMap(\.tree.path).filter(FileStat.exists)
        guard !roots.isEmpty else { return }
        let ignored = services.appDataPaths
        let monitor = ChangeMonitor(paths: roots, since: eventID) { [weak self] batch in
            Task { @MainActor in self?.noteChanges(batch, roots: roots, ignored: ignored) }
        }
        changeMonitor = monitor
        monitor.start()
    }

    func stopMonitoring() {
        changeMonitor?.stop()
        changeMonitor = nil
    }

    private func noteChanges(_ batch: ChangeMonitor.Batch, roots: [String], ignored: [String]) {
        guard core != nil else { return }
        if batch.mustRescanEverything {
            staleRoots.formUnion(roots)
            return
        }
        for path in batch.paths where !ignored.contains(where: { PathPolicy.isWithin(path, $0) }) {
            if let root = roots.first(where: { PathPolicy.isWithin(path, $0) }) { staleRoots.insert(root) }
        }
    }

    /// Names of the locations that changed, for banners.
    var staleLocationNames: [String] {
        guard let core else { return [] }
        return core.roots.filter { staleRoots.contains($0.tree.path ?? "") }.map(\.coverage.location.displayName)
    }

    // MARK: Refresh

    /// Reads only the locations that changed, reusing everything else. Same safety as a scan: read-only.
    func refreshChangedLocations() {
        guard let core, let settings = scanSettings, session == nil, !refreshing, !staleRoots.isEmpty else { return }
        let request = scanRequest(settings)
        comparisonBase = (core.roots.map(\.tree), core.finishedAt)
        changeCursor = Self.cursor(for: settings.locations)
        refreshingRoots = staleRoots
        refreshing = true
        let includesCaches = scan.includesCaches
        scan = ScanUIState()
        scan.includesCaches = includesCaches
        scan.contentEnabled = settings.contentAnalysis
        scan.roots = settings.locations.map { RootCoverage(location: $0) }
        for phase in ScanPhase.allCases { scan.phases[phase] = .waiting }
        let session = ScanSession(request: request, refresh: RefreshBase(previous: core, previousContent: content, changedRoots: staleRoots))
        listen(to: session)
    }

    /// After a refresh, plan items for files that changed or vanished leave the plan; they would be
    /// skipped at cleanup anyway.
    func keepPlanItems(present result: CoreScanResult) {
        let paths = Set(result.files.map(\.path))
        let fileSections: Set<PlanSection> = [.duplicates, .similar, .largeFiles]
        plan.removeAll { item in
            fileSections.contains(item.section) && item.targets.contains { target in
                !paths.contains(target.path) && result.roots.contains { root in
                    root.tree.path.map { PathPolicy.isWithin(target.path, $0) } ?? false
                }
            }
        }
    }

    var refreshFraction: Double { scan.fraction }
}
