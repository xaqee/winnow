import Domain
import NativeIntegration
import SwiftUI

/// Whether the results on screen are current: reopened from an earlier session, refreshing, or
/// out of date because files changed since.
struct ResultsFreshnessBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.refreshing {
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Refreshing changed folders").font(.system(size: 12, weight: .semibold))
                    ProgressBar(fraction: model.refreshFraction, height: 4)
                }
                Button("Stop") { model.stopScan() }.controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .card()
        } else if !model.staleRoots.isEmpty {
            let names = model.staleLocationNames
            AdaptiveStack(spacing: 12) {
                HStack(spacing: 12) {
                    IconBadge(symbol: "arrow.triangle.2.circlepath", size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(names.isEmpty ? "Files changed since this scan" : "\(ListFormatter.localizedString(byJoining: names)) changed since this scan")
                            .font(.system(size: 13, weight: .semibold))
                        Muted("Refresh reads only the changed folders again. Everything else is kept.")
                    }
                }
                Spacer(minLength: 0)
                Button("Refresh") { model.refreshChangedLocations() }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .card()
        } else if model.scanIsOverdue, let lastScan = model.lastScan {
            AdaptiveStack(spacing: 12) {
                HStack(spacing: 12) {
                    IconBadge(symbol: "calendar.badge.clock", size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your last scan was \(Fmt.relative(lastScan))").font(.system(size: 13, weight: .semibold))
                        Muted("A new scan shows what changed since then. It only reads.")
                    }
                }
                Spacer(minLength: 0)
                Button("New Scan…") { model.beginNewScan() }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .card()
        } else if model.resultsAreSaved, let core = model.core {
            Muted("Saved results from \(Fmt.relative(core.finishedAt)), checked against the disk when Winnow opened.", size: 12)
        }
    }
}

/// Folders and files that grew or shrank most since the scan before this one.
struct ChangesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let summary = model.changeSummary, !summary.changes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                AdaptiveStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Changed since \(Fmt.day(summary.previousScan))").font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                    Muted("\(Fmt.bytes(summary.grew)) more · \(Fmt.bytes(summary.shrank)) less")
                }
                VStack(spacing: 0) {
                    ForEach(Array(summary.changes.enumerated()), id: \.element.id) { index, change in
                        ChangeRow(change: change)
                        if index < summary.changes.count - 1 { Divider().overlay(Palette.line) }
                    }
                }
                .cardList()
                Muted("Compared folder by folder in the locations both scans covered. Small files are summarized, so small changes are not listed.")
            }
        }
    }
}

private struct ChangeRow: View {
    let change: FolderChange

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: change.delta > 0 ? "arrow.up.right" : "arrow.down.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(change.delta > 0 ? Palette.warn : Palette.ok)
                .frame(width: 16)
                .accessibilityLabel(change.delta > 0 ? "Grew" : "Shrank")
            Image(nsImage: NSWorkspace.shared.icon(forFile: change.path)).resizable().frame(width: 20, height: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(change.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                Muted(change.before == 0 ? "New · \(Fmt.parent(change.path))" : change.after == 0 ? "Gone · \(Fmt.parent(change.path))"
                      : "\(Fmt.bytes(change.before)) → \(Fmt.bytes(change.after)) · \(Fmt.parent(change.path))", size: 11)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text((change.delta > 0 ? "+" : "−") + Fmt.bytes(abs(change.delta)))
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
            if change.after > 0 { RevealButton(path: change.path) }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 42)
        .contextMenu {
            if change.after > 0 { FileContextMenu(path: change.path, excludeFolder: change.isFile ? nil : change.path, opensFile: change.isFile) }
        }
    }
}

/// Space macOS or other apps manage. Winnow explains it and links to the right place; it never cleans it.
struct ManagedStorageSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let rows = model.managedRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                AdaptiveStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Managed elsewhere").font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                    Button("Open Storage Settings") {
                        Finder.openSettings("x-apple.systempreferences:com.apple.settings.Storage")
                    }
                    .buttonStyle(.link)
                    .foregroundStyle(Palette.accentText)
                    .font(.system(size: 12))
                }
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: row.icon).frame(width: 18).foregroundStyle(Palette.text3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title).font(.system(size: 12, weight: .semibold))
                                Muted(verbatim: row.detail, size: 11).fixedSize(horizontal: false, vertical: true)
                                if !row.paths.isEmpty {
                                    Muted(verbatim: row.paths.prefix(3).map { Fmt.path($0) }.joined(separator: " · ")
                                          + (row.paths.count > 3 ? String(localized: " and \(row.paths.count - 3) more") : ""), size: 11)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            Spacer(minLength: 8)
                            if let size = row.size {
                                Text(Fmt.bytes(size)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            }
                            if let first = row.paths.first { RevealButton(path: first) }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        if index < rows.count - 1 { Divider().overlay(Palette.line) }
                    }
                }
                .cardList()
            }
        }
    }
}
