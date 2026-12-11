import NativeIntegration
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let groups = model.historyGroups.compactMap { group -> HistoryGroup? in
            guard model.isSearching else { return group }
            let items = group.items.filter { item in
                model.matchesSearch(text: item.title) || item.records.contains { model.matchesSearch($0.originalPath) }
            }
            return items.isEmpty ? nil : HistoryGroup(id: group.id, date: group.date, items: items)
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if model.trashWaitingSize > 0 {
                    AdaptiveStack(spacing: 14) {
                        HStack(spacing: 14) {
                            IconBadge(symbol: Icon.trash)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(Fmt.bytes(model.trashWaitingSize)) is waiting in Trash").font(.system(size: 13, weight: .semibold))
                                Muted("It still uses disk space until you empty Trash in Finder.").fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 0)
                        Button("Open Trash in Finder") { Finder.openTrash() }
                            .padding(.leading, widthClass == .compact ? 50 : 0)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .surface(RoundedRectangle(cornerRadius: Radius.card, style: .continuous), border: Palette.accent.opacity(0.7))
                }
                if groups.isEmpty && model.isSearching {
                    EmptyState(symbol: "magnifyingglass", title: "No matches", message: "No cleanups match “\(model.searchText)”.")
                } else if groups.isEmpty {
                    EmptyState(symbol: Icon.history, title: "No cleanups yet",
                               message: "Everything you move to Trash appears here, so you can put it back while it is still in Trash.")
                }
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        AdaptiveStack(spacing: 8) {
                            Text("\(Fmt.day(group.date)), \(group.date.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer(minLength: 0)
                            Muted(verbatim: group.summary)
                        }
                        VStack(spacing: 0) {
                            ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                                HistoryRow(item: item)
                                if index < group.items.count - 1 { Divider().overlay(Palette.line) }
                            }
                        }
                        .cardList()
                    }
                }
                if !groups.isEmpty {
                    Muted("Restoring never replaces a file. If the original place is taken, you choose another folder. After Trash is emptied, items cannot be restored.")
                }
            }
            .frame(maxWidth: widthClass.contentMaxWidth)
            .padding(.horizontal, widthClass.pagePadding)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
        }
        .task { await model.reloadHistory() }
    }
}

private struct HistoryRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass
    let item: HistoryItem

    var body: some View {
        let status = item.status
        let compact = widthClass == .compact
        HStack(spacing: 11) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1).truncationMode(.middle)
                Muted(verbatim: item.records.first?.message ?? item.location).lineLimit(1).truncationMode(.middle)
                if compact {
                    HStack(spacing: 8) {
                        Muted(verbatim: Fmt.bytes(item.size))
                        Pill(verbatim: status.text, style: status.style)
                    }
                    .padding(.top, 3)
                }
            }
            Spacer(minLength: 8)
            if !compact {
                Muted(verbatim: Fmt.bytes(item.size))
                Pill(verbatim: status.text, style: status.style)
            }
            if item.canRestore {
                Button {
                    model.restore(item)
                } label: {
                    Label("Restore", systemImage: Icon.restore)
                }
                .controlSize(.small)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, compact ? 14 : 16)
        .padding(.vertical, 8)
        .frame(minHeight: 46)
        .contextMenu {
            let inTrash = item.records.compactMap { $0.state == .moved ? $0.trashPath : nil }
            if !inTrash.isEmpty {
                Button("Show in Trash") { NSWorkspace.shared.activateFileViewerSelecting(inTrash.map { URL(fileURLWithPath: $0) }) }
            }
            if let first = item.records.first {
                Button("Copy Original Path") { model.copyPath(first.originalPath) }
            }
        }
    }
}
