import Categorization
import CleanupRules
import Domain
import DuplicateEngine
import FileAccess
import Foundation
import SemanticSimilarity

public enum ScanPhase: String, Sendable, CaseIterable {
    case measuring, caches, duplicates, largeFiles
}

public enum PhaseState: Sendable, Hashable { case waiting, running, done, skipped }

public enum ScanDiscovery: Sendable, Hashable {
    case measured(bytes: Int64, locations: Int)
    case unreadable(count: Int)
    case caches(bytes: Int64, developerBytes: Int64)
    case duplicates(groups: Int, bytes: Int64)
    case largeFiles(count: Int, bytes: Int64)
    case similar(pairs: Int)
    case categorized(files: Int)
}

public struct ScanProgress: Sendable, Hashable {
    public let fraction: Double
    public let files: Int
    public let bytes: Int64
}

public struct CoreScanResult: Sendable {
    public let roots: [RootScanResult]
    public let files: [FileRecord]
    public let duplicates: [DuplicateGroup]
    public let cacheFindings: [CacheFinding]
    public let largeFiles: [FileRecord]
    public let downloads: [FileRecord]
    /// Metadata-only categories. Content-aware ones arrive later in `ContentAnalysisResult`.
    public let categories: [CategoryPrediction]
    public let wasStopped: Bool
    public let finishedAt: Date
    public let volume: VolumeInfo
    public let contentAnalysisPending: Bool
    /// Whole folders that are verified copies of each other.
    public var duplicateFolders: [DuplicateFolderPair] = []
}

extension CoreScanResult {
    /// The same result with freshly measured cache findings.
    public func replacingCacheFindings(_ findings: [CacheFinding]) -> CoreScanResult {
        CoreScanResult(roots: roots, files: files, duplicates: duplicates, cacheFindings: findings, largeFiles: largeFiles,
                       downloads: downloads, categories: categories, wasStopped: wasStopped, finishedAt: finishedAt, volume: volume,
                       contentAnalysisPending: contentAnalysisPending, duplicateFolders: duplicateFolders)
    }
}

public struct ContentAnalysisResult: Sendable {
    public let categories: [CategoryPrediction]
    public let nearDuplicates: [NearDuplicatePair]
    public let analyzedFiles: Int
    public let wasStopped: Bool
    public let limits: [String]
}

public enum ScanEvent: Sendable {
    case progress(ScanProgress)
    case phase(ScanPhase, PhaseState)
    case root(RootCoverage)
    case discovery(ScanDiscovery)
    case contentProgress(done: Int, total: Int)
    case core(CoreScanResult)
    case content(ContentAnalysisResult)
    case finished
}

/// An earlier result to build on: locations outside `changedRoots` are reused as they are.
public struct RefreshBase: Sendable {
    public let previous: CoreScanResult
    public let previousContent: ContentAnalysisResult?
    /// Canonical root paths to read again.
    public let changedRoots: Set<String>

    public init(previous: CoreScanResult, previousContent: ContentAnalysisResult?, changedRoots: Set<String>) {
        self.previous = previous
        self.previousContent = previousContent
        self.changedRoots = changedRoots
    }
}

/// Runs one scan. Read-only from start to finish: nothing here can modify files.
/// Blocking work runs on dedicated serial queues; results stream back as events.
public final class ScanSession: Sendable {
    public let request: ScanRequest
    /// Set for a refresh: only changed locations are read again.
    public let refresh: RefreshBase?
    public let events: AsyncStream<ScanEvent>
    private let continuation: AsyncStream<ScanEvent>.Continuation
    private let coreCancel = CancellationFlag()
    private let contentCancel = CancellationFlag()
    private let gate = PauseGate()
    private let throttle = Throttle(perSecond: 10)

    private static let enumerationQueue = DispatchQueue(label: "clearspace.scan.enumeration", qos: .userInitiated)
    private static let hashQueue = DispatchQueue(label: "clearspace.scan.hash", qos: .userInitiated)
    private static let contentQueue = DispatchQueue(label: "clearspace.scan.content", qos: .utility)

    public init(request: ScanRequest, refresh: RefreshBase? = nil) {
        self.request = request
        self.refresh = refresh
        (events, continuation) = AsyncStream.makeStream(of: ScanEvent.self, bufferingPolicy: .unbounded)
        // Nobody is listening any more (the listener was cancelled): stop the work instead of
        // finishing a scan whose results would be thrown away.
        continuation.onTermination = { [coreCancel, contentCancel, gate] _ in
            coreCancel.cancel()
            contentCancel.cancel()
            gate.setPaused(false)
        }
    }

    /// Measures known cache and developer locations on their own, for example after saved results
    /// are reopened (cache contents change too often to keep).
    public static func measureCaches(_ request: ScanRequest, cancel: CancellationFlag = CancellationFlag()) async -> [CacheFinding] {
        await BlockingWork.run(on: enumerationQueue) {
            RuleEvaluator(home: request.policy.home, policy: request.policy, apps: request.installedApps).evaluate(cancel: cancel)
        }
    }

    public func start() {
        Task.detached(priority: .userInitiated) { [self] in await run() }
    }

    /// Stops everything. Results gathered so far are delivered and marked incomplete.
    public func stop() {
        coreCancel.cancel()
        contentCancel.cancel()
        gate.setPaused(false)
    }

    public func stopContentAnalysis() {
        contentCancel.cancel()
        gate.setPaused(false)
    }

    public func setContentPaused(_ paused: Bool) { gate.setPaused(paused) }

    /// Both the scan and content analysis were told to stop.
    var isStopped: Bool { coreCancel.isCancelled && contentCancel.isCancelled }

    private func emit(_ event: ScanEvent) { continuation.yield(event) }

    private var weights: [ScanPhase: Double] {
        var w: [ScanPhase: Double] = [.measuring: 55, .duplicates: 35, .largeFiles: 3]
        if request.includeAppCaches { w[.caches] = 7 }
        let total = w.values.reduce(0, +)
        return w.mapValues { $0 / total }
    }

    private func fraction(_ phase: ScanPhase, _ within: Double) -> Double {
        let w = weights
        let before = ScanPhase.allCases.prefix(while: { $0 != phase }).reduce(0) { $0 + (w[$1] ?? 0) }
        return min(1, before + (w[phase] ?? 0) * min(1, max(0, within)))
    }

    func run() async {
        let request = request
        let cancel = coreCancel
        let locations = PathPolicy.collapseNested(request.locations.map(\.path)).compactMap { path in
            request.locations.first { $0.path == path }
        }

        // 1. Folder sizes.
        emit(.phase(.measuring, .running))
        var roots: [RootScanResult] = []
        var rescanned = Set<String>()
        var filesBefore = 0
        var bytesBefore: Int64 = 0
        for (index, location) in locations.enumerated() {
            if cancel.isCancelled { break }
            let canonical = FileStat.canonicalPath(location.path) ?? location.path
            if let refresh, !refresh.changedRoots.contains(canonical),
               let old = refresh.previous.roots.first(where: { $0.tree.path == canonical }),
               old.coverage.state == .done || old.coverage.state == .partial {
                roots.append(old)
                filesBefore += old.coverage.files
                bytesBefore += old.coverage.allocatedBytes
                emit(.root(old.coverage))
                continue
            }
            rescanned.insert(canonical)
            emit(.root(RootCoverage(location: location, state: .scanning)))
            let base = (index, filesBefore, bytesBefore)
            let result = await BlockingWork.run(on: Self.enumerationQueue) { [self] in
                MetadataScanner(location: location, policy: request.policy, cancel: cancel) { [self] files, bytes, _ in
                    guard throttle.shouldFire() else { return }
                    let within = (Double(base.0) + (1 - exp(-Double(files) / 40_000)) * 0.95) / Double(max(1, locations.count))
                    emit(.progress(ScanProgress(fraction: fraction(.measuring, within), files: base.1 + files, bytes: base.2 + bytes)))
                }.run()
            }
            roots.append(result)
            filesBefore += result.coverage.files
            bytesBefore += result.coverage.allocatedBytes
            emit(.root(result.coverage))
        }
        for location in locations where !roots.contains(where: { $0.coverage.location == location }) {
            emit(.root(RootCoverage(location: location, state: .stopped)))
        }
        let files = roots.flatMap(\.files)
        emit(.phase(.measuring, .done))
        emit(.discovery(.measured(bytes: bytesBefore, locations: roots.filter { ![.denied, .missing, .notScanned].contains($0.coverage.state) }.count)))
        let unreadable = roots.reduce(0) { $0 + $1.coverage.unreadable }
        if unreadable > 0 { emit(.discovery(.unreadable(count: unreadable))) }

        // 2. Known cache and developer locations.
        var findings: [CacheFinding] = []
        if request.includeAppCaches && !cancel.isCancelled {
            emit(.phase(.caches, .running))
            emit(.progress(ScanProgress(fraction: fraction(.caches, 0), files: filesBefore, bytes: bytesBefore)))
            findings = await BlockingWork.run(on: Self.enumerationQueue) {
                RuleEvaluator(home: request.policy.home, policy: request.policy, apps: request.installedApps).evaluate(cancel: cancel)
            }
            let selectable = findings.filter(\.isSelectable)
            emit(.discovery(.caches(
                bytes: selectable.filter { $0.rule.category != .developer }.reduce(0) { $0 + $1.allocatedSize },
                developerBytes: selectable.filter { $0.rule.category == .developer }.reduce(0) { $0 + $1.allocatedSize }
            )))
            emit(.phase(.caches, cancel.isCancelled ? .skipped : .done))
        } else {
            emit(.phase(.caches, .skipped))
        }

        // 3. Verified identical copies, then whole folders made of them.
        var duplicates: [DuplicateGroup] = []
        var duplicateFolders: [DuplicateFolderPair] = []
        if !cancel.isCancelled {
            emit(.phase(.duplicates, .running))
            let home = request.policy.home
            let finder = DuplicateFinder(
                preferredKeeperFolders: ["Documents", "Pictures", "Movies", "Music"].map { home + "/" + $0 },
                discouragedKeeperFolders: [request.downloadsPath, home + "/Desktop"]
            )
            let fb = filesBefore, bb = bytesBefore
            let previous = refresh.map { refresh in
                let current = Set(files.map(\.path))
                return refresh.previous.duplicates.map { group in
                    DuplicateGroup(id: group.id, contentHash: group.contentHash, eachSize: group.eachSize,
                                   copies: group.copies.filter { current.contains($0.path) }, suggestedKeeper: group.suggestedKeeper,
                                   warnings: group.warnings, verifiedAt: group.verifiedAt)
                }
            }
            let changed = rescanned
            duplicates = await BlockingWork.run(on: Self.hashQueue) { [self] in
                let report: (DuplicateFinder.Progress) -> Void = { [self] progress in
                    guard throttle.shouldFire() else { return }
                    let within = progress.bytesTotal > 0 ? Double(progress.bytesDone) / Double(progress.bytesTotal) : 1
                    emit(.progress(ScanProgress(fraction: fraction(.duplicates, within), files: fb, bytes: bb)))
                }
                if let previous {
                    return finder.refreshGroups(previous: previous, files: files, changedRoots: changed, cancel: cancel, progress: report)
                }
                return finder.findGroups(in: files, cancel: cancel, progress: report)
            }
            let groups = duplicates
            duplicateFolders = await BlockingWork.run(on: Self.hashQueue) {
                cancel.isCancelled ? [] : DuplicateFolderFinder().find(groups: groups, cancel: cancel)
            }
            emit(.discovery(.duplicates(groups: duplicates.count, bytes: duplicates.reduce(0) { $0 + $1.reclaimableSize })))
            emit(.phase(.duplicates, cancel.isCancelled ? .skipped : .done))
        } else {
            emit(.phase(.duplicates, .skipped))
        }

        // 4. Large, old and downloaded files.
        emit(.phase(.largeFiles, .running))
        let now = Date()
        let candidates = files.filter { !$0.isCloudBacked }
        let large = candidates
            .filter { request.largeFileCriteria.matches($0, now: now) }
            .sorted { $0.size > $1.size }
        let downloadKinds: Set<String> = ["dmg", "pkg", "mpkg", "zip", "rar", "7z", "tar", "gz", "tgz", "xip", "iso", "bz2", "xz"]
        let downloads = candidates
            .filter { PathPolicy.isWithin($0.path, request.downloadsPath) && downloadKinds.contains($0.fileExtension) && $0.size >= 1_000_000 }
            .sorted { $0.size > $1.size }
        emit(.discovery(.largeFiles(count: large.count, bytes: large.reduce(0) { $0 + $1.size })))
        emit(.phase(.largeFiles, .done))

        let metadataCategories = request.contentAnalysis ? [] : files.flatMap { file in
            autoreleasepool { Categorizer(mode: .metadataOnly).classify(file) }
        }
        if !request.contentAnalysis {
            emit(.discovery(.categorized(files: Set(metadataCategories.map(\.file.path)).count)))
        }
        emit(.progress(ScanProgress(fraction: 1, files: filesBefore, bytes: bytesBefore)))

        let runContent = request.contentAnalysis && !cancel.isCancelled
        emit(.core(CoreScanResult(
            roots: roots, files: files, duplicates: duplicates, cacheFindings: findings, largeFiles: Array(large.prefix(5_000)),
            downloads: Array(downloads.prefix(5_000)), categories: metadataCategories, wasStopped: cancel.isCancelled,
            finishedAt: Date(), volume: VolumeReader.bootVolume(), contentAnalysisPending: runContent, duplicateFolders: duplicateFolders
        )))

        if runContent {
            let result: ContentAnalysisResult
            let refreshed = rescanned
            if let refresh, let old = refresh.previousContent {
                // Only refreshed locations are read again; labels and pairs elsewhere are kept.
                let current = Set(files.map(\.path))
                let isKept: (FileRecord) -> Bool = { !refreshed.contains($0.rootPath) && current.contains($0.path) }
                let fresh = await analyzeContent(files: files.filter { refreshed.contains($0.rootPath) }, duplicates: duplicates)
                result = ContentAnalysisResult(
                    categories: old.categories.filter { isKept($0.file) } + fresh.categories,
                    nearDuplicates: old.nearDuplicates.filter { isKept($0.a) && isKept($0.b) } + fresh.nearDuplicates,
                    analyzedFiles: old.analyzedFiles + fresh.analyzedFiles, wasStopped: fresh.wasStopped,
                    limits: fresh.limits + [String(localized: "Look-alikes between a refreshed folder and an unchanged one appear after a full scan")]
                )
            } else {
                result = await analyzeContent(files: files, duplicates: duplicates)
            }
            emit(.discovery(.similar(pairs: result.nearDuplicates.filter(\.isActionable).count)))
            emit(.discovery(.categorized(files: Set(result.categories.map(\.file.path)).count)))
            emit(.content(result))
        }
        emit(.finished)
        continuation.finish()
    }

    /// 5. Content understanding: categories from contents plus similar-file discovery.
    /// Runs after the metadata scan at lower priority, with its own pause and stop.
    func analyzeContent(files: [FileRecord], duplicates: [DuplicateGroup]) async -> ContentAnalysisResult {
        let cancel = contentCancel
        let categorizer = Categorizer(mode: .contentAware)
        let nearFinder = NearDuplicateFinder(exactGroups: duplicates)
        let categoryFiles = files.filter { categorizer.wantsContent($0) }
        let images = NearDuplicateFinder.images(in: files)
        let documents = NearDuplicateFinder.documents(in: files)
        let videos = NearDuplicateFinder.videos(in: files)
        let total = categoryFiles.count + images.count + documents.count + videos.count
        let counter = ProgressCounter(total: total) { [self] done, total in emit(.contentProgress(done: done, total: total)) }
        let control = WorkControl(cancel: cancel, gate: gate) { counter.increment() }
        emit(.contentProgress(done: 0, total: total))

        let (categories, imagePairs, documentPairs) = await BlockingWork.run(on: Self.contentQueue) {
            var predictions: [CategoryPrediction] = []
            for file in files {
                if categorizer.wantsContent(file) {
                    guard control.checkpoint() else { break }
                }
                // One pool per file: this block runs for the whole pass, so objects that PDFKit,
                // Vision and NSString autorelease would otherwise pile up until it returns.
                predictions += autoreleasepool { categorizer.classify(file, cancel: cancel) }
            }
            let imagePairs = cancel.isCancelled ? [] : nearFinder.imagePairs(images, control: control)
            let documentPairs = cancel.isCancelled ? [] : nearFinder.documentPairs(documents, control: control)
            return (predictions, imagePairs, documentPairs)
        }
        let videoPairs = cancel.isCancelled ? [] : await nearFinder.videoPairs(videos, control: control)
        counter.flush()

        var limits: [String] = []
        let allImages = files.filter { ImageAnalyzerExtensions.images.contains($0.fileExtension) }.count
        if allImages > NearDuplicateFinder.maxImages { limits.append(String(localized: "Compared the \(NearDuplicateFinder.maxImages.formatted()) largest pictures")) }
        limits.append(String(localized: "Audio files are matched only when identical"))
        let order: [SimilarityRelationship: Int] = [.likelyCopy: 0, .editedVersion: 1, .related: 2]
        let pairs = (imagePairs + documentPairs + videoPairs).sorted {
            (order[$0.relationship] ?? 3, -$0.potentialSize) < (order[$1.relationship] ?? 3, -$1.potentialSize)
        }
        return ContentAnalysisResult(categories: categories, nearDuplicates: pairs, analyzedFiles: counter.done,
                                     wasStopped: cancel.isCancelled, limits: limits)
    }
}

enum ImageAnalyzerExtensions {
    static let images: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "webp", "bmp"]
}

/// Thread-safe counter that reports at a bounded rate.
final class ProgressCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    private let total: Int
    private let throttle = Throttle(perSecond: 8)
    private let report: @Sendable (Int, Int) -> Void

    init(total: Int, report: @escaping @Sendable (Int, Int) -> Void) {
        self.total = total
        self.report = report
    }

    var done: Int { lock.withLock { value } }

    func increment() {
        let current = lock.withLock {
            value += 1
            return value
        }
        if throttle.shouldFire() { report(min(current, total), total) }
    }

    func flush() { report(done, total) }
}
