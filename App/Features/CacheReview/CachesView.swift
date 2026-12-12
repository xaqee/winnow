import Domain
import SwiftUI

struct CachesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        @Bindable var model = model
        let rows = model.findings(for: model.cacheSegment).filter { model.matchesSearch(text: $0.title) || model.matchesSearch($0.location) }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                AdaptiveStack {
                    Picker("Kind", selection: $model.cacheSegment) {
                        Text("App Caches").tag(CacheSegment.appCaches)
                        Text("System Caches").tag(CacheSegment.system)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Spacer(minLength: 0)
                    Muted("\(Fmt.count("^[\(rows.filter(\.isSelectable).count) location](inflect: true)")) to review")
                }
                if model.cacheSegment == .system {
                    Muted("A folder in ~/Library/Caches can be chosen only when an installed app has exactly its name, and is cleaned only while that app is closed. macOS manages its own caches, so those stay.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                if widthClass == .wide && !rows.isEmpty {
                    // Two columns of cards, so each explanation keeps a readable line length.
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        ForEach(Array(stride(from: 0, to: rows.count, by: 2)), id: \.self) { start in
                            GridRow {
                                ForEach(rows[start..<min(start + 2, rows.count)]) { finding in
                                    CacheRow(finding: finding)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                        .cardList()
                                }
                            }
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, finding in
                            CacheRow(finding: finding)
                            if index < rows.count - 1 { Divider().overlay(Palette.line) }
                        }
                        if rows.isEmpty {
                            Muted(verbatim: emptyMessage)
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .cardList()
                }
                if !model.developerFindings.isEmpty {
                    Button {
                        model.go(.developer)
                    } label: {
                        Label("Xcode data and project build folders are under Developer", systemImage: Icon.developer)
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.link)
                    .foregroundStyle(Palette.accentText)
                }
                AdaptiveStack {
                    Muted("Rebuilding costs time or internet. It is a storage choice, not a repair.")
                    Spacer(minLength: 0)
                    Button(model.reviewed.contains(.caches) ? "Back to Overview" : "Finish Review") { model.finishReview(.caches) }
                        .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: widthClass.contentMaxWidth)
            .padding(.horizontal, widthClass.pagePadding)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
        }
    }

    var emptyMessage: String {
        if model.isSearching { return String(localized: "Nothing here matches “\(model.searchText)”.") }
        return switch model.cacheSegment {
        case .appCaches: String(localized: "No app caches found in known locations.")
        case .system: String(localized: "No caches found in ~/Library/Caches.")
        case .developer: String(localized: "No developer storage found in known locations.")
        }
    }
}

struct CacheRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass
    let finding: CacheFinding

    var body: some View {
        let item = model.cacheItem(finding)
        let compact = widthClass == .compact
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: compact ? .top : .center, spacing: 11) {
                Group {
                    if finding.isSelectable {
                        Toggle("Add \(finding.title) to plan", isOn: Binding(get: { model.isInPlan(item.id) }, set: { model.setInPlan(item, $0) }))
                            .toggleStyle(.checkbox)
                            .labelsHidden()
                    } else {
                        Image(systemName: Icon.lock).foregroundStyle(Palette.text3).font(.system(size: 11))
                    }
                }
                .frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    AdaptiveStack(spacing: 8) {
                        Text(finding.title).font(.system(size: 13, weight: .semibold))
                        if let newest = finding.newestModification { Muted("Last changed \(Fmt.relative(newest))") }
                    }
                    Text(finding.rule.rebuild + ".").font(.system(size: 12)).foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                    Muted(verbatim: Fmt.path(finding.location), size: 11).lineLimit(1).truncationMode(.middle)
                    if compact {
                        FlowLayout(spacing: 8, lineSpacing: 6) {
                            size
                            status
                        }
                        .padding(.top, 2)
                    }
                }
                Spacer(minLength: 8)
                if !compact {
                    status
                    size.frame(width: 70, alignment: .trailing)
                }
                RevealButton(path: finding.location)
            }
            if !finding.breakdown.isEmpty {
                FolderBreakdown(folders: finding.breakdown, isExpanded: Binding(
                    get: { model.expandedCacheFindings.contains(finding.id) },
                    set: { if $0 { model.expandedCacheFindings.insert(finding.id) } else { model.expandedCacheFindings.remove(finding.id) } }
                ))
                .padding(.leading, 27)
            }
        }
        .padding(.horizontal, compact ? 14 : 16)
        .padding(.vertical, 9)
        .frame(minHeight: 56)
        .contextMenu {
            FileContextMenu(path: finding.location, item: finding.isSelectable ? model.cacheItem(finding) : nil,
                            excludeFolder: finding.location, opensFile: false)
        }
    }

    var size: some View {
        Text(Fmt.bytes(finding.allocatedSize))
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
    }

    /// Why a cache cannot be selected right now: trailing in a row, below the text when compact.
    @ViewBuilder
    var status: some View {
        if finding.rule.requiresOwnerClosed && model.isRunning(finding.rule.ownerBundleIDs), let name = finding.rule.ownerName {
            Button("Quit \(name)") { model.quitOwner(finding.rule.ownerBundleIDs, name: name) }
                .controlSize(.small)
                .help("\(name) is open. Its cache is skipped while it runs.")
        }
        if !finding.isSelectable {
            Pill(verbatim: finding.rule.lockLabel ?? String(localized: "Protected"))
        }
    }
}

/// What a locked row holds, one line per item, so the user can look in Finder and decide for themselves.
private struct FolderBreakdown: View {
    let folders: [CacheFolder]
    @Binding var isExpanded: Bool

    var body: some View {
        DisclosureGroup("\(Fmt.count("^[\(folders.count) item](inflect: true)")) inside", isExpanded: $isExpanded) {
            VStack(spacing: 0) {
                ForEach(folders) { folder in
                    HStack(spacing: 8) {
                        Text(folder.name).lineLimit(1).truncationMode(.middle)
                        if folder.isPartlyUnreadable {
                            Muted("Partly unreadable", size: 11)
                                .help("macOS did not allow reading everything inside, so the size shown is a minimum.")
                        }
                        Spacer(minLength: 8)
                        Text(Fmt.bytes(folder.allocatedSize)).monospacedDigit().foregroundStyle(Palette.text2)
                        RevealButton(path: folder.path)
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(.top, 4)
        }
        .font(.system(size: 12))
    }
}
