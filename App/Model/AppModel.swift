import CleanupExecution
import CleanupRules
import Domain
import FileAccess
import Foundation
import LocalModel
import NativeIntegration
import Observation
import ScanEngine
import SwiftUI

enum Stage { case onboarding, scanning, main }

enum Screen: String, Hashable, CaseIterable {
    case overview, explorer, duplicates, similar, categories, caches, largeFiles, history, apps, developer

    var title: String {
        switch self {
        case .overview: String(localized: "Overview")
        case .explorer: String(localized: "Disk Explorer")
        case .duplicates: String(localized: "Identical Copies")
        case .similar: String(localized: "Similar Files")
        case .categories: String(localized: "Smart Categories")
        case .caches: String(localized: "Caches")
        case .largeFiles: String(localized: "Large Files")
        case .history: String(localized: "History")
        case .apps: String(localized: "Applications")
        case .developer: String(localized: "Developer")
        }
    }

    var icon: String {
        switch self {
        case .overview: Icon.overview
        case .explorer: Icon.explorer
        case .duplicates: Icon.duplicates
        case .similar: Icon.similar
        case .categories: Icon.categories
        case .caches: Icon.caches
        case .largeFiles: Icon.large
        case .history: Icon.history
        case .apps: Icon.apps
        case .developer: Icon.developer
        }
    }

    var subtitle: String {
        switch self {
        case .overview: ""
        case .explorer: String(localized: "What fills your Mac, folder by folder")
        case .duplicates: String(localized: "Choose which copy stays")
        case .similar: String(localized: "Look-alikes, compared side by side")
        case .categories: String(localized: "Labels made on this Mac")
        case .caches: String(localized: "Apps rebuild these when needed")
        case .largeFiles: String(localized: "Big files you may have forgotten")
        case .history: String(localized: "Restore anything still in Trash")
        case .apps: String(localized: "Remove apps with the files they keep")
        case .developer: String(localized: "Build folders and tool caches")
        }
    }

    var area: ReviewArea? { ReviewArea(rawValue: rawValue) }
}

enum ReviewArea: String, CaseIterable {
    case duplicates, caches, largeFiles, similar, categories

    var screen: Screen { Screen(rawValue: rawValue)! }
}

enum NearDecision: Hashable { case keepBoth, trashA, trashB }
enum CacheSegment: Hashable { case appCaches, system, developer }
enum AppSegment: Hashable { case installed, leftovers }
enum DuplicateSegment: Hashable { case files, folders }
enum LargeSegment: Hashable { case large, downloads }

enum AboutPage: String, CaseIterable, Identifiable {
    case overview, safety, credits

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: String(localized: "Overview")
        case .safety: String(localized: "Safety")
        case .credits: String(localized: "Credits")
        }
    }

    var icon: String {
        switch self {
        case .overview: Icon.explorer
        case .safety: Icon.shield
        case .credits: "heart"
        }
    }
}

enum SheetKind: String, Identifiable {
    case plan, result, export
    var id: String { rawValue }
}

struct FolderChoice: Identifiable, Hashable {
    let path: String
    let name: String
    var isOn: Bool
    let isCustom: Bool
    let isVolume: Bool
    var id: String { path }
}

struct ScanUIState {
    var fraction = 0.0
    var files = 0
    var bytes: Int64 = 0
    var startedAt = Date()
    var finishedAt: Date?
    var phases: [ScanPhase: PhaseState] = [:]
    var roots: [RootCoverage] = []
    var discoveries: [ScanDiscovery] = []
    var contentDone = 0
    var contentTotal = 0
    var contentPaused = false
    var contentRunning = false
    var coreFinished = false
    var stopping = false
    var includesCaches = true
    var contentEnabled = true
}

@MainActor
@Observable
final class AppModel {
    let services: AppServices
    @ObservationIgnored private let prefs = Preferences()

    // Shell
    var stage: Stage
    /// The launch intro covers the window once per app run.
    var showingSplash: Bool
    var playIntro: Bool { didSet { prefs.playIntro = playIntro } }
    var aboutPage: AboutPage = .overview
    var onboardingStep = 0
    var screen: Screen = .overview
    var appearance: Appearance { didSet { prefs.appearance = appearance } }
    var trayOpen = true
    var sheet: SheetKind?
    var toast: String?
    var previewURL: URL?
    var showInMenuBar: Bool { didSet { prefs.showInMenuBar = showInMenuBar } }
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    /// Filters every list by name or folder. Never changes what a scan found.
    var searchText = ""

    // Onboarding
    var folders: [FolderChoice] = []
    var includeAppCaches: Bool { didSet { prefs.includeAppCaches = includeAppCaches } }
    var contentAnalysis: Bool { didSet { prefs.contentAnalysis = contentAnalysis } }
    var exclusions: [String] {
        didSet {
            prefs.exclusions = exclusions
            services.updateExclusions(exclusions)
        }
    }
    var presets: [ScanPreset] { didSet { prefs.presets = presets } }

    // Scan
    var scan = ScanUIState()
    @ObservationIgnored var session: ScanSession?
    /// Delivers the current session's events. Replaced (and the old one cancelled) with every new session.
    @ObservationIgnored var sessionTask: Task<Void, Never>?

    // Saved results and change tracking
    /// What grew or shrank since the scan before this one.
    var changeSummary: ScanChangeSummary?
    /// Locations with changes since these results were taken (canonical root paths).
    var staleRoots: Set<String> = []
    var restoringSavedScan = false
    /// The results were reopened from an earlier session rather than scanned just now.
    var resultsAreSaved = false
    var refreshing = false
    var systemLoad: SystemLoad = .normal
    @ObservationIgnored var refreshingRoots: Set<String> = []
    @ObservationIgnored var scanSettings: ScanSettings?
    @ObservationIgnored var changeCursor: ChangeCursor?
    @ObservationIgnored var changeMonitor: ChangeMonitor?
    @ObservationIgnored var comparisonBase: (trees: [TreeNode], date: Date)?
    @ObservationIgnored var saveTask: Task<Void, Never>?
    /// Stops the cache measurement that runs after saved results are reopened.
    @ObservationIgnored var cacheMeasureCancel: CancellationFlag?

    // Results
    var core: CoreScanResult?
    var content: ContentAnalysisResult?
    var volume: VolumeInfo
    var removedPaths: Set<String> = []
    /// Biggest files on disk, picked once per scan for the Overview.
    var largestFileCandidates: [FileRecord] = []
    var completedItemIDs: Set<String> = []
    var lastScan: Date?

    // Review
    var reviewed: Set<ReviewArea> = []
    var currentGroupID: String?
    var seenGroups: Set<String> = []
    var keepers: [String: String] = [:]
    var currentPairID: String?
    var seenPairs: Set<String> = []
    var nearDecisions: [String: NearDecision] = [:]
    var selectedCategory: CategoryID = .screenshots
    var categorySort: FileSort = .size
    var explorerSort: FileSort = .size
    var categoryDecisions: [String: CategoryDecision] = [:]
    var cacheSegment: CacheSegment = .appCaches
    /// Locked cache rows whose contents list is open.
    var expandedCacheFindings: Set<String> = []
    var largeSegment: LargeSegment = .large
    var largeCriteria: LargeFileCriteria {
        didSet {
            prefs.largeCriteria = largeCriteria
            recomputeLargeFiles()
        }
    }
    /// Files matching `largeCriteria`, recomputed when the scan or the criteria change.
    var largeMatches: [FileRecord] = []
    var explorerStack: [TreeNode] = []
    var explorerSelection: TreeNode?
    var runningOwnerIDs: Set<String> = []

    // Applications, developer storage and folder copies
    var apps: [InstalledApp] = []
    var leftovers: [LeftoverItem] = []
    var appsLoading = false
    var appsLoaded = false
    var appSegment: AppSegment = .installed
    var selectedAppID: String?
    /// Related paths chosen per app (bundle ID). The app bundle itself is always part of its item.
    var appIncludes: [String: Set<String>] = [:]
    var projectArtifacts: [ProjectArtifact] = []
    var duplicateSegment: DuplicateSegment = .files
    /// Pair ID → the folder that stays.
    var folderKeepers: [String: String] = [:]
    var managedRows: [ManagedStorage] = []

    // On-device language model (opt-in): search phrases and label explanations
    var useLocalModel: Bool { didSet { prefs.useLocalModel = useLocalModel } }
    var categoryQuery: SearchInterpretation?
    var interpretingQuery = false
    /// Prediction ID → explanation written on this Mac, or the rule evidence when none passed checks.
    var explanations: [String: String] = [:]
    @ObservationIgnored var explaining: Set<String> = []
    @ObservationIgnored var queryTask: Task<Void, Never>?

    // Monitoring, reminders and history retention
    var lowSpaceAlerts: Bool { didSet { prefs.lowSpaceAlerts = lowSpaceAlerts; if lowSpaceAlerts { askForNotifications() } } }
    var lowSpaceThreshold: Int64 { didSet { prefs.lowSpaceThreshold = lowSpaceThreshold } }
    var reminderInterval: ScanReminderInterval {
        didSet {
            prefs.reminderInterval = reminderInterval
            if reminderInterval != .off { askForNotifications() }
        }
    }
    var historyRetention: HistoryRetention { didSet { prefs.historyRetention = historyRetention; applyHistoryRetention() } }
    var notificationsDenied = false
    var loginItemState: LoginItem.State = .off
    var readings: [VolumeReading] = []
    var trendDays = 30
    @ObservationIgnored var monitorTask: Task<Void, Never>?
    /// Opens the main window from places without a SwiftUI environment (notifications).
    @ObservationIgnored var openMainWindow: (() -> Void)?

    // Plan and recovery
    var plan: [PlanItem] = []
    var executing = false
    var lastReport: ExecutionReport?
    var history: [ActionRecord] = []

    init() {
        let prefs = Preferences()
        services = AppServices(exclusions: prefs.exclusions)
        Fmt.home = services.home
        appearance = prefs.appearance
        includeAppCaches = prefs.includeAppCaches
        contentAnalysis = prefs.contentAnalysis
        exclusions = prefs.exclusions
        showInMenuBar = prefs.showInMenuBar
        presets = prefs.presets
        useLocalModel = prefs.useLocalModel
        lowSpaceAlerts = prefs.lowSpaceAlerts
        lowSpaceThreshold = prefs.lowSpaceThreshold
        reminderInterval = prefs.reminderInterval
        historyRetention = prefs.historyRetention
        largeCriteria = prefs.largeCriteria
        playIntro = prefs.playIntro
        showingSplash = prefs.playIntro
        lastScan = prefs.lastScan
        volume = VolumeReader.bootVolume()
        stage = prefs.onboarded ? .main : .onboarding
        folders = Self.defaultFolders(home: services.home, deselected: Set(prefs.deselectedFolders), custom: prefs.customFolders)
        categoryDecisions = (try? services.overrides?.all()) ?? [:]
        refreshRunningApps()
        Task {
            await reloadHistory()
            applyHistoryRetention()
        }
        if stage == .main { restoreSavedScan() }
        loginItemState = LoginItem.state
        loadReadings()
        startBackgroundChecks()
    }

    // MARK: Onboarding

    static func defaultFolders(home: String, deselected: Set<String>, custom: [String]) -> [FolderChoice] {
        let standard = ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music"].map { home + "/" + $0 }
            .filter(FileStat.exists)
        return standard.map {
            FolderChoice(path: $0, name: PathPolicy.lastComponent($0), isOn: !deselected.contains($0), isCustom: false, isVolume: false)
        } + custom.filter(FileStat.exists).map {
            FolderChoice(path: $0, name: FileManager.default.displayName(atPath: $0), isOn: !deselected.contains($0), isCustom: true,
                         isVolume: $0.hasPrefix("/Volumes/") && $0.split(separator: "/").count == 2)
        }
    }

    func toggleFolder(_ id: String) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].isOn.toggle()
        persistFolderChoices()
    }

    func addFolders() {
        let urls = Finder.chooseFolders(message: String(localized: "Choose folders or drives for Mac Cleaner to analyze. Scanning only reads."))
        for url in urls {
            let path = FileStat.canonicalPath(url.path) ?? url.path
            guard !folders.contains(where: { $0.path == path }) else { continue }
            folders.append(FolderChoice(path: path, name: FileManager.default.displayName(atPath: path), isOn: true, isCustom: true,
                                        isVolume: path.hasPrefix("/Volumes/") && path.split(separator: "/").count == 2))
        }
        persistFolderChoices()
    }

    func removeFolder(_ id: String) {
        folders.removeAll { $0.id == id && $0.isCustom }
        persistFolderChoices()
    }

    func persistFolderChoices() {
        prefs.deselectedFolders = folders.filter { !$0.isOn }.map(\.path)
        prefs.customFolders = folders.filter(\.isCustom).map(\.path)
    }

    var canStartScan: Bool { folders.contains(where: \.isOn) || includeAppCaches }

    func beginNewScan() {
        guard stage != .scanning else { return }
        onboardingStep = 1
        stage = .onboarding
    }

    func cancelNewScan() {
        stage = .main
        onboardingStep = 0
    }

    // MARK: Scanning

    func startScan() {
        guard canStartScan else { return }
        prefs.onboarded = true
        comparisonBase = core.map { ($0.roots.map(\.tree), $0.finishedAt) }
        resetResults()
        let locations = folders.filter(\.isOn).map { ScanLocation(path: $0.path, displayName: $0.name) }
        let request = ScanRequest(locations: locations, includeAppCaches: includeAppCaches, contentAnalysis: contentAnalysis,
                                  policy: services.policy(), downloadsPath: services.home + "/Downloads",
                                  installedApps: services.installedApps, largeFileCriteria: largeCriteria)
        scanSettings = ScanSettings(request)
        changeCursor = Self.cursor(for: locations)
        scan = ScanUIState()
        scan.includesCaches = includeAppCaches
        scan.contentEnabled = contentAnalysis
        scan.roots = locations.map { RootCoverage(location: $0) }
        for phase in ScanPhase.allCases { scan.phases[phase] = .waiting }
        let session = ScanSession(request: request)
        stage = .scanning
        listen(to: session)
    }

    /// Makes `session` the current one and starts it. Events from a session that is no longer
    /// current (stopped, then replaced) are dropped, so its late results never reach the model.
    func listen(to session: ScanSession) {
        sessionTask?.cancel()
        self.session = session
        session.start()
        sessionTask = Task { [weak self] in
            for await event in session.events {
                guard let self, self.session === session else { break }
                self.handle(event)
            }
        }
    }

    func stopScan() {
        scan.stopping = true
        session?.stop()
    }

    func toggleContentPause() {
        scan.contentPaused.toggle()
        session?.setContentPaused(scan.contentPaused)
    }

    func stopContentAnalysis() {
        session?.stopContentAnalysis()
    }

    func seeResults() {
        guard core != nil else { return }
        stage = .main
        screen = .overview
    }

    func handle(_ event: ScanEvent) {
        switch event {
        case let .progress(progress):
            scan.fraction = max(scan.fraction, progress.fraction)
            scan.files = max(scan.files, progress.files)
            scan.bytes = max(scan.bytes, progress.bytes)
        case let .phase(phase, state):
            scan.phases[phase] = state
        case let .root(coverage):
            if let index = scan.roots.firstIndex(where: { $0.id == coverage.id }) { scan.roots[index] = coverage }
        case let .discovery(discovery):
            scan.discoveries.removeAll { Self.sameKind($0, discovery) }
            scan.discoveries.append(discovery)
        case let .contentProgress(done, total):
            scan.contentRunning = true
            scan.contentDone = done
            scan.contentTotal = total
        case let .core(result):
            if refreshing { keepPlanItems(present: result) }
            core = result
            volume = result.volume
            scan.coreFinished = true
            scan.finishedAt = result.finishedAt
            scan.fraction = 1
            scan.contentRunning = result.contentAnalysisPending
            lastScan = result.finishedAt
            prefs.lastScan = result.finishedAt
            largestFileCandidates = Self.largest(result.files, limit: 30)
            recomputeLargeFiles()
            findProjectArtifacts()
            computeManagedStorage()
            refreshRunningApps()
            buildExplorerRoot()
            if !duplicateGroups.contains(where: { $0.id == currentGroupID }) { currentGroupID = duplicateGroups.first?.id }
            if refreshing {
                staleRoots.subtract(refreshingRoots)
                refreshingRoots = []
            }
            resultsAreSaved = false
            compareWithPreviousScan(result)
            saveSnapshot()
            startMonitoring(since: changeCursor?.eventID)
        case let .content(result):
            content = result
            scan.contentRunning = false
            if !nearPairs.contains(where: { $0.id == currentPairID }) { currentPairID = nearPairs.first?.id }
            saveSnapshot()
            if !(categoryCounts[selectedCategory].map { $0.count > 0 } ?? false) {
                selectedCategory = CategoryID.allCases.first { (categoryCounts[$0]?.count ?? 0) > 0 } ?? .screenshots
            }
            if stage == .main { showToast(String(localized: "Finished understanding contents")) }
        case .finished:
            scan.contentRunning = false
            session = nil
            if refreshing {
                refreshing = false
                showToast(String(localized: "Refreshed changed folders"))
            }
        }
    }

    private static func sameKind(_ a: ScanDiscovery, _ b: ScanDiscovery) -> Bool {
        switch (a, b) {
        case (.measured, .measured), (.unreadable, .unreadable), (.caches, .caches), (.duplicates, .duplicates),
             (.largeFiles, .largeFiles), (.similar, .similar), (.categorized, .categorized): true
        default: false
        }
    }

    private func resetResults() {
        session?.stop()
        session = nil
        sessionTask?.cancel()
        sessionTask = nil
        cacheMeasureCancel?.cancel()
        cacheMeasureCancel = nil
        stopMonitoring()
        refreshing = false
        resultsAreSaved = false
        staleRoots = []
        changeSummary = nil
        core = nil
        content = nil
        removedPaths = []
        largestFileCandidates = []
        largeMatches = []
        projectArtifacts = []
        folderKeepers = [:]
        completedItemIDs = []
        reviewed = []
        currentGroupID = nil
        seenGroups = []
        keepers = [:]
        currentPairID = nil
        seenPairs = []
        nearDecisions = [:]
        explorerStack = []
        explorerSelection = nil
        plan = []
        lastReport = nil
        explanations = [:]
        explaining = []
        queryTask?.cancel()
        queryTask = nil
        categoryQuery = nil
        interpretingQuery = false
        ThumbnailLoader.shared.removeAll()
    }

    var isContentAnalyzing: Bool { scan.contentRunning && content == nil && core?.contentAnalysisPending == true }
    var contentFraction: Double { scan.contentTotal > 0 ? Double(scan.contentDone) / Double(scan.contentTotal) : 0 }

    // MARK: Shell helpers

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func finishSplash() {
        showingSplash = false
    }

    func toggleAppearance() {
        let effectiveDark = appearance == .dark || (appearance == .system && NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        appearance = effectiveDark ? .light : .dark
    }

    var isDarkAppearance: Bool {
        appearance == .dark || (appearance == .system && NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
    }

    func refreshVolume() {
        volume = VolumeReader.bootVolume()
    }

    func refreshRunningApps() {
        // Per-app cache owners are only known once a scan has found their folders.
        let ids = Set(RuleCatalog.rules.flatMap(\.ownerBundleIDs) + (core?.cacheFindings ?? []).flatMap(\.rule.ownerBundleIDs)
            + apps.map(\.bundleID))
        runningOwnerIDs = Set(RunningApps.running(Array(ids)).compactMap(\.bundleIdentifier))
    }

    func quitOwner(_ bundleIDs: [String], name: String) {
        if RunningApps.requestQuit(bundleIDs) {
            showToast(String(localized: "Asked \(name) to quit. It may ask you to save first."))
        } else {
            showToast(String(localized: "\(name) did not accept the request to quit. Quit it yourself, then try again."))
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.refreshRunningApps()
        }
    }

    func isRunning(_ bundleIDs: [String]) -> Bool { !runningOwnerIDs.isDisjoint(with: bundleIDs) }

    func quickLook(_ path: String) { previewURL = URL(fileURLWithPath: path) }

    func clearHistory() {
        services.clearHistory()
        Task { await reloadHistory() }
    }

    func clearCategoryCorrections() {
        try? services.overrides?.clearAll()
        categoryDecisions = [:]
    }
}

