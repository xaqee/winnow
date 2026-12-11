import AppKit
import Domain
import FileAccess
import Foundation

/// A saved scan scope. It holds only what to read, never what to clean.
struct ScanPreset: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
    var folders: [String]
    var includeAppCaches: Bool
    var contentAnalysis: Bool
}

extension Preferences {
    var presets: [ScanPreset] {
        get { defaults.data(forKey: "presets").flatMap { try? JSONDecoder().decode([ScanPreset].self, from: $0) } ?? [] }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "presets") }
    }

    var largeCriteria: LargeFileCriteria {
        get { defaults.data(forKey: "largeCriteria").flatMap { try? JSONDecoder().decode(LargeFileCriteria.self, from: $0) } ?? .standard }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "largeCriteria") }
    }
}

extension AppModel {
    // MARK: Search

    /// Case- and diacritic-insensitive match on a file's name or folder. An empty search matches everything.
    func matchesSearch(_ path: String) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        return Fmt.path(path).range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    func matchesSearch(text: String) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    var isSearching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    // MARK: Large files

    func recomputeLargeFiles() {
        guard let core else {
            largeMatches = []
            return
        }
        let criteria = largeCriteria
        let now = Date()
        largeMatches = core.files.filter { criteria.matches($0, now: now) }.sorted { $0.size > $1.size }
    }

    // MARK: Presets

    /// Built in, so a first-time user has sensible starting points. They are not stored.
    var builtInPresets: [ScanPreset] {
        let home = services.home
        func existing(_ names: [String]) -> [String] { names.map { home + "/" + $0 }.filter(FileStat.exists) }
        return [
            ScanPreset(name: String(localized: "Everyday"), folders: existing(["Desktop", "Documents", "Downloads"]), includeAppCaches: true, contentAnalysis: true),
            ScanPreset(name: String(localized: "Media"), folders: existing(["Pictures", "Movies", "Music"]), includeAppCaches: false, contentAnalysis: true),
            ScanPreset(name: String(localized: "Developer"), folders: existing(["Developer", "Projects", "Documents"]), includeAppCaches: true, contentAnalysis: false),
        ]
    }

    /// Turns on exactly the preset's folders, adding any that are not listed yet.
    func applyPreset(_ preset: ScanPreset) {
        for path in preset.folders where FileStat.exists(path) && !folders.contains(where: { $0.path == path }) {
            folders.append(FolderChoice(path: path, name: FileManager.default.displayName(atPath: path), isOn: true, isCustom: true,
                                        isVolume: path.hasPrefix("/Volumes/") && path.split(separator: "/").count == 2))
        }
        for index in folders.indices { folders[index].isOn = preset.folders.contains(folders[index].path) }
        includeAppCaches = preset.includeAppCaches
        contentAnalysis = preset.contentAnalysis
        persistFolderChoices()
    }

    func saveCurrentAsPreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = ScanPreset(name: String(trimmed.prefix(40)), folders: folders.filter(\.isOn).map(\.path),
                                includeAppCaches: includeAppCaches, contentAnalysis: contentAnalysis)
        presets.removeAll { $0.name.caseInsensitiveCompare(preset.name) == .orderedSame }
        presets.append(preset)
        showToast(String(localized: "Saved “\(preset.name)”"))
    }

    func deletePreset(_ preset: ScanPreset) {
        presets.removeAll { $0.id == preset.id }
    }

    /// Starts a scan of a preset from anywhere (menu bar, menus). Goes through the normal scan path.
    func scanWithPreset(_ preset: ScanPreset) {
        guard stage != .scanning else { return }
        applyPreset(preset)
        if canStartScan { startScan() } else { beginNewScan() }
    }

    // MARK: Drag and drop

    /// Folders dropped on the window or the Dock icon: show the scan step with only those chosen.
    /// Nothing starts until the user confirms.
    @discardableResult
    func prepareScan(of urls: [URL]) -> Bool {
        guard stage != .scanning else { return false }
        let paths = urls.compactMap { url -> String? in
            guard url.isFileURL, let path = FileStat.canonicalPath(url.path),
                  case let .success(snapshot) = FileStat.snapshot(atPath: path), snapshot.kind == .directory else { return nil }
            return path
        }
        guard !paths.isEmpty else {
            showToast(String(localized: "Drop folders or drives to scan them."))
            return false
        }
        // Only the folder choice changes; the cache and content switches keep the user's settings.
        applyPreset(ScanPreset(name: String(localized: "Dropped"), folders: paths, includeAppCaches: includeAppCaches, contentAnalysis: contentAnalysis))
        onboardingStep = 1
        stage = .onboarding
        NSApp.activate()
        return true
    }

    // MARK: File actions shared by context menus

    func copyPath(_ path: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
        showToast(String(localized: "Copied the path"))
    }

    func open(_ path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    /// Adds a folder to the exclusions, which apply to every future scan and every cleanup route,
    /// and drops plan items inside it right away.
    func exclude(_ folder: String) {
        guard !exclusions.contains(where: { PathPolicy.isWithin(folder, $0) }) else { return }
        exclusions = (exclusions.filter { !PathPolicy.isWithin($0, folder) } + [folder]).sorted()
        let dropped = plan.filter { item in item.targets.contains { PathPolicy.isWithin($0.path, folder) } }
        for item in dropped { removeFromPlan(item.id) }
        showToast(String(localized: "“\(PathPolicy.lastComponent(folder))” will not be scanned or cleaned")
            + (dropped.isEmpty ? "" : String(localized: " · \(Fmt.count("^[\(dropped.count) item](inflect: true)")) left the plan")))
    }
}

enum FileSort: String, CaseIterable, Identifiable {
    case size, name, date
    var id: String { rawValue }
    var title: String {
        switch self {
        case .size: String(localized: "Size")
        case .name: String(localized: "Name")
        case .date: String(localized: "Date Modified")
        }
    }
}
