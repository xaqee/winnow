#if DEBUG
import AppKit
import CleanupExecution
import Darwin
import Domain
import ScanEngine
import SwiftUI

/// Debug-only: in demo mode, "Trash" is a folder inside the demo home so trying the app
/// never touches the real Trash.
struct DemoTrashFileSystem: MutationFileSystem {
    let folder: String

    func moveToTrash(_ path: String) throws -> String {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let destination = folder + "/" + UUID().uuidString.prefix(6) + " " + PathPolicy.lastComponent(path)
        guard rename(path, destination) == 0 else { throw MutationError.posix(errno) }
        return destination
    }

    func moveWithoutReplacing(_ source: String, to destination: String) throws {
        try TrashFileSystem().moveWithoutReplacing(source, to: destination)
    }
}

/// Debug-only: in demo mode, installed apps are the bundles in the demo home's Applications
/// folder, so per-app caches behave the same whatever is installed on this Mac.
struct DemoInstalledApps: InstalledAppLookup {
    let folder: String

    func appName(forBundleID bundleID: String) -> String? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.first { name in
            name.hasSuffix(".app") && Bundle(path: folder + "/" + name)?.bundleIdentifier == bundleID
        }.map { ($0 as NSString).deletingPathExtension }
    }
}

/// Debug-only UI walkthrough: drives the model through every screen and writes window
/// snapshots, for visual review without Screen Recording permission.
/// Launch with: -ClearSpaceDemoHome <dir> -ClearSpaceSnapshotDir <dir> [-ClearSpaceSnapshotSize <w>x<h>]
@MainActor
enum DemoDriver {
    static func runIfRequested(_ model: AppModel, openWindow: OpenWindowAction) {
        guard let dir = UserDefaults.standard.string(forKey: "ClearSpaceSnapshotDir") else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        Task { await walk(model, openWindow: openWindow, dir: dir) }
    }

    static func walk(_ model: AppModel, openWindow: OpenWindowAction, dir: String) async {
        func pause(_ seconds: Double = 0.8) async { try? await Task.sleep(for: .seconds(seconds)) }
        func snap(_ name: String) async {
            await pause()
            capture(name, dir: dir)
        }

        model.appearance = .light
        // Optional window content size, e.g. -ClearSpaceSnapshotSize 880x600, to review layouts.
        if let size = UserDefaults.standard.string(forKey: "ClearSpaceSnapshotSize")?.split(separator: "x").compactMap({ Double($0) }),
           size.count == 2, let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 700 }) {
            window.setContentSize(NSSize(width: size[0], height: size[1]))
        }
        if model.showingSplash {
            await pause(0.6)
            capture("00-splash-1-filling", dir: dir)
            await pause(0.7)
            capture("00-splash-2-clearing", dir: dir)
            await pause(0.75)
            capture("00-splash-3-settled", dir: dir)
            while model.showingSplash { await pause(0.05) }
            await pause(0.15)
            capture("00-splash-4-reveal", dir: dir)
            await pause(0.6)
            model.appearance = .dark
            model.showingSplash = true
            await pause(1.3)
            capture("00-splash-dark", dir: dir)
            while model.showingSplash { await pause(0.1) }
            model.appearance = .light
        }
        openWindow(id: "about")
        for page in AboutPage.allCases {
            model.aboutPage = page
            await pause(1.5)
            capture(windowTitled: "About Mac Cleaner", "00-about-\(page.rawValue)", dir: dir)
        }
        model.appearance = .dark
        model.aboutPage = .overview
        await pause(1.5)
        capture(windowTitled: "About Mac Cleaner", "00-about-overview-dark", dir: dir)
        NSApp.windows.first { $0.title == "About Mac Cleaner" }?.close()
        openWindow(id: "privacy")
        await pause(1.5)
        capture(windowTitled: "Privacy Policy", "00-privacy-dark", dir: dir)
        model.appearance = .light
        await pause(1.0)
        capture(windowTitled: "Privacy Policy", "00-privacy", dir: dir)
        NSApp.windows.first { $0.title == "Privacy Policy" }?.close()
        model.appearance = .light
        model.stage = .onboarding
        model.onboardingStep = 0
        await snap("01-welcome")
        model.onboardingStep = 1
        await snap("02-folders")
        model.startScan()
        try? await Task.sleep(for: .milliseconds(250))
        capture("03-scanning", dir: dir)
        while model.core == nil || model.isContentAnalyzing { await pause(0.3) }
        await snap("04-scan-done")
        let finishedScan = model.scan
        model.scan = midScan(from: finishedScan, at: .measuring)
        await snap("04a-scanning-measuring")
        model.appearance = .dark
        model.scan = midScan(from: finishedScan, at: .duplicates)
        await snap("04b-scanning-duplicates-dark")
        model.appearance = .light
        model.scan = finishedScan
        // Demo-only free-space history in the demo's own storage, so the trend chart has something to show.
        if let store = model.services.scanIndex, model.volume.totalCapacity > 0 {
            for day in stride(from: 28, through: 1, by: -3) {
                let available = model.volume.availableCapacity + Int64(day) * 900_000_000 - Int64(day % 2) * 2_500_000_000
                _ = try? store.record(VolumeReading(date: Date().addingTimeInterval(-Double(day) * 86_400), volumeName: model.volume.name,
                                                    total: model.volume.totalCapacity, available: available), minimumInterval: 0)
            }
            model.loadReadings()
        }
        model.seeResults()
        await snap("05-overview")
        // The trend sits below the fold; render it on its own.
        let trend = ImageRenderer(content: StorageTrendSection().environment(model).frame(width: 640).padding(20).background(Color.white))
        trend.scale = 2
        if let image = trend.cgImage {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/05a-trend.png"))
        }
        model.go(.explorer)
        await snap("06-explorer")
        if let first = model.explorerStack.first?.children.first(where: \.isDrillable) { model.drill(first) }
        await snap("07-explorer-folder")
        model.go(.duplicates)
        await snap("08-duplicates")
        model.go(.similar)
        if let pair = model.nearPairs.first(where: \.isActionable) { model.decide(.trashB, for: pair) }
        await snap("09-similar")
        if let next = model.nearPairs.dropFirst().first { model.openPair(next.id) }
        await snap("10-similar-2")
        model.go(.categories)
        await snap("11-categories")
        model.selectedCategory = .receipts
        await snap("12-categories-receipts")
        model.selectedCategory = .videos
        await snap("12-categories-videos")
        model.searchCategories("screenshots")
        await pause(1)
        await snap("12a-categories-phrase")
        model.categoryQuery = nil
        model.go(.caches)
        if let finding = model.findings(for: .appCaches).first(where: \.isSelectable) { model.setInPlan(model.cacheItem(finding), true) }
        await snap("13-caches")
        model.cacheSegment = .developer
        if let finding = model.findings(for: .developer).first(where: \.isSelectable) { model.setInPlan(model.cacheItem(finding), true) }
        await snap("14-developer")
        model.cacheSegment = .system
        if let finding = model.findings(for: .system).first(where: \.isSelectable) { model.setInPlan(model.cacheItem(finding), true) }
        await snap("14a-system-caches")
        model.expandedCacheFindings = ["user.caches.unidentified"]
        await snap("14b-system-caches-inside")
        model.expandedCacheFindings = []
        model.go(.largeFiles)
        if let file = model.largeFiles.first { model.setInPlan(model.fileItem(file), true) }
        await snap("15-large")
        model.go(.developer)
        if let artifact = model.projectArtifacts.first { model.setInPlan(model.artifactItem(artifact), true) }
        await snap("15a-developer")
        model.go(.duplicates)
        model.duplicateSegment = .folders
        if let pair = model.folderPairs.first { model.setFolderCopy(pair, inPlan: true) }
        await snap("15b-folder-copies")
        model.duplicateSegment = .files
        model.go(.apps)
        while !model.appsLoaded { await pause(0.2) }
        model.selectedAppID = model.apps.first { $0.bundleID == "com.example.Sketchpad" }?.id ?? model.selectedAppID
        if let app = model.selectedApp { model.setAppInPlan(app, true) }
        await snap("15c-apps")
        model.appSegment = .leftovers
        await snap("15d-leftovers")
        model.appSegment = .installed
        model.searchText = "lisbon"
        model.go(.explorer)
        await snap("15e-search")
        model.searchText = ""
        model.go(.overview)
        await snap("16-overview-plan")
        model.sheet = .export
        await snap("16a-export")
        model.sheet = nil
        model.openPlan()
        await snap("17-plan-sheet")
        model.runPlan()
        while model.executing { await pause(0.2) }
        await snap("18-result-sheet")
        model.sheet = nil
        model.go(.history)
        await snap("19-history")
        if let item = model.historyGroups.first?.items.first(where: \.canRestore) { model.restore(item) }
        await snap("20-history-restored")
        // The Overview before a scan, as on a later launch: results gone, Trash still waiting.
        let results = model.core
        model.core = nil
        model.go(.overview)
        await snap("20a-ready")
        model.appearance = .dark
        await snap("20b-ready-dark")
        model.core = results
        model.appearance = .dark
        model.go(.overview)
        await snap("21-overview-dark")
        model.go(.duplicates)
        await snap("22-duplicates-dark")
        model.go(.similar)
        await snap("23-similar-dark")
        model.go(.explorer)
        await snap("24-explorer-dark")
        FileHandle.standardError.write(Data("DEMO-DONE\n".utf8))
        NSApp.terminate(nil)
    }

    /// The demo home scans in a moment, so build an in-progress state from the finished one
    /// to review the scan screen mid-flight.
    static func midScan(from finished: ScanUIState, at current: ScanPhase) -> ScanUIState {
        var scan = finished
        let order = ScanPhase.allCases.filter { finished.includesCaches || $0 != .caches }
        let index = order.firstIndex(of: current) ?? 0
        for (position, phase) in order.enumerated() {
            scan.phases[phase] = position < index ? .done : position == index ? .running : .waiting
        }
        scan.coreFinished = false
        scan.finishedAt = nil
        scan.startedAt = Date().addingTimeInterval(-47)
        scan.contentRunning = false
        if current == .measuring {
            let half = scan.roots.count / 2
            for position in scan.roots.indices where position >= half {
                scan.roots[position].state = position == half ? .scanning : .waiting
                scan.roots[position].allocatedBytes = 0
            }
            scan.fraction = 0.31
            scan.files = finished.files / 2
            scan.bytes = finished.bytes / 2
            scan.discoveries = []
        } else {
            scan.fraction = 0.72
            scan.discoveries = finished.discoveries.filter {
                switch $0 {
                case .measured, .unreadable, .caches: true
                default: false
                }
            }
        }
        return scan
    }

    static func capture(windowTitled title: String, _ name: String, dir: String) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.title == title }) else { return }
        write(window, to: "\(dir)/\(name).png")
    }

    static func capture(_ name: String, dir: String) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 700 && $0.sheetParent == nil }) else { return }
        write(window, to: "\(dir)/\(name).png")
        if let sheet = window.attachedSheet { write(sheet, to: "\(dir)/\(name)-sheet.png") }
    }

    static func write(_ window: NSWindow, to path: String) {
        // Prefer the window server's composited image of our own window (shows glass and
        // vibrancy); fall back to drawing the view hierarchy.
        typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        // Without Screen Recording permission the window server returns a blank image;
        // -ClearSpaceSnapshotDrawViews YES draws the views instead.
        if !UserDefaults.standard.bool(forKey: "ClearSpaceSnapshotDrawViews"), let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
           let symbol = dlsym(handle, "CGWindowListCreateImage"),
           let image = unsafeBitCast(symbol, to: CreateImage.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 | 1 << 3)?.takeRetainedValue(),
           image.width > 1 {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            return
        }
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
