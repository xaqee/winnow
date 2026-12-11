import AppKit
import CleanupExecution
import Domain
import Foundation

/// Finder integration. Opening Trash is as far as the product goes: emptying it stays a
/// user action in Finder.
@MainActor
public enum Finder {
    public static func reveal(_ paths: [String]) {
        let urls = paths.map { URL(fileURLWithPath: $0) }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    public static func openTrash() {
        let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".Trash")
        NSWorkspace.shared.open(trash)
    }

    public static func open(_ path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    /// Files and Folders, where macOS lists the folders this app asked for. Never Full Disk
    /// Access: the app does not need it.
    public static func openPrivacySettings() {
        openSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")
    }

    /// Opens a System Settings pane. Pane links are not guaranteed between macOS versions, so
    /// System Settings itself opens when one is not recognized.
    public static func openSettings(_ link: String) {
        if let url = URL(string: link), NSWorkspace.shared.open(url) { return }
        if let settings = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") {
            NSWorkspace.shared.openApplication(at: settings, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Asks the user for folders or drives to scan.
    public static func chooseFolders(message: String, allowsMultiple: Bool = true) -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = allowsMultiple
        panel.canCreateDirectories = false
        panel.message = message
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.urls : []
    }
}

/// Running-application state for cleanup rules that require their owner to be closed.
@MainActor
public enum RunningApps {
    public static func running(_ bundleIDs: [String]) -> [NSRunningApplication] {
        let ids = Set(bundleIDs)
        return NSWorkspace.shared.runningApplications.filter { app in
            app.bundleIdentifier.map(ids.contains) ?? false
        }
    }

    public static func isRunning(_ bundleIDs: [String]) -> Bool { !running(bundleIDs).isEmpty }

    /// Politely asks the apps to quit, exactly like choosing Quit from their menu. They may
    /// ask to save documents. Never forces. Returns whether any of them accepted the request.
    @discardableResult
    public static func requestQuit(_ bundleIDs: [String]) -> Bool {
        running(bundleIDs).reduce(false) { asked, app in app.terminate() || asked }
    }
}

/// Owner check used by the executor. Hops to the main actor to read workspace state.
public struct WorkspaceOwnerCheck: OwnerActivityChecking {
    public init() {}

    public func runningOwners(_ bundleIDs: [String]) async -> [String] {
        await MainActor.run {
            RunningApps.running(bundleIDs).map { $0.localizedName ?? $0.bundleIdentifier ?? "The app" }
        }
    }
}

/// Installed apps as LaunchServices knows them. A match needs the app's own Info.plist to
/// carry exactly the requested bundle identifier; the app is never launched.
public struct WorkspaceInstalledApps: InstalledAppLookup {
    public init() {}

    public func appName(forBundleID bundleID: String) -> String? {
        for url in NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID) {
            guard let bundle = Bundle(url: url), bundle.bundleIdentifier == bundleID else { continue }
            let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            return name.flatMap { $0.isEmpty ? nil : $0 } ?? url.deletingPathExtension().lastPathComponent
        }
        return nil
    }
}
