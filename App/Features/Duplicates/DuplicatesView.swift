import Domain
import SwiftUI

/// Shared queue used by Identical Copies and Similar Files: a floating glass column beside the
/// detail, or a glass bar above it with a jump menu when the detail column is compact.
struct ReviewQueue<Item: Identifiable>: View where Item.ID == String {
    let items: [Item]
    let currentID: String?
    let seen: Set<String>
    let progressLabel: String
    let title: (Item) -> String
    let meta: (Item) -> String
    /// File whose preview identifies the item in the queue.
    let preview: (Item) -> FileRecord
    let select: (String) -> Void
    @Environment(\.widthClass) private var widthClass

    var fraction: Double { items.isEmpty ? 0 : Double(items.filter { seen.contains($0.id) }.count) / Double(items.count) }

    var body: some View {
        if widthClass == .compact { bar } else { column }
    }

    var bar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel(verbatim: progressLabel)
                Spacer(minLength: 8)
                Menu {
                    ForEach(items) { item in
                        Button { select(item.id) } label: {
                            Label(title(item), systemImage: item.id == currentID ? "arrow.right" : seen.contains(item.id) ? Icon.check : "circle")
                        }
                    }
                } label: {
                    Label("Jump to", systemImage: "list.bullet")
                }
                .menuStyle(.button)
                .controlSize(.small)
                .fixedSize()
            }
            ProgressBar(fraction: fraction, height: 4)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .padding([.horizontal, .top], 10)
    }

    var column: some View {
        VStack(alignment: .leading, spacing: 2) {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(verbatim: progressLabel)
                ProgressBar(fraction: fraction, height: 4)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(items) { item in
                            Button {
                                select(item.id)
                            } label: {
                                HStack(spacing: 8) {
                                    StatusDot(done: seen.contains(item.id))
                                    FilePreview(file: preview(item), size: 28, opensQuickLook: false)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(title(item)).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                                        Muted(verbatim: meta(item), size: 11).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .frame(minHeight: 44)
                                // Concentric with the panel: its corner radius less the 8-point inset.
                                .background(item.id == currentID ? Palette.selection : .clear,
                                            in: RoundedRectangle(cornerRadius: Radius.card - 8, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                            .accessibilityAddTraits(item.id == currentID ? .isSelected : [])
                        }
                    }
                }
                .onChange(of: currentID) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 14)
        // Floats inset from the window edge; the total width matches the old edge-to-edge column.
        .frame(width: widthClass == .wide ? 278 : 222)
        .frame(maxHeight: .infinity, alignment: .top)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .padding([.leading, .vertical], 10)
    }
}

struct DuplicatesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if !(model.core?.duplicateFolders.isEmpty ?? true) {
                HStack {
                    Picker("Show", selection: $model.duplicateSegment) {
                        Text("Files").tag(DuplicateSegment.files)
                        Text("Whole Folders · \(model.folderPairs.count)").tag(DuplicateSegment.folders)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
            }
            if model.duplicateSegment == .folders && !(model.core?.duplicateFolders.isEmpty ?? true) {
                FolderCopiesView()
            } else {
                FileCopiesView()
            }
        }
    }
}

private struct FileCopiesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let groups = model.duplicateGroups.filter { $0.copies.contains { model.matchesSearch($0.path) } }
        if let group = groups.first(where: { $0.id == model.currentGroup?.id }) ?? groups.first {
            let layout = widthClass == .compact ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                ReviewQueue(items: groups, currentID: group.id, seen: model.seenGroups,
                            progressLabel: "\(groups.filter { model.seenGroups.contains($0.id) }.count) of \(groups.count) reviewed",
                            title: \.displayName,
                            meta: { "\($0.copies.count) copies · \(Fmt.bytes($0.eachSize)) each" },
                            preview: \.keeperRecord,
                            select: model.openGroup)
                ScrollView {
                    GroupDetail(group: group, isFirst: groups.first?.id == group.id, isLast: groups.last?.id == group.id)
                        .frame(maxWidth: widthClass == .wide ? 1000 : 660)
                        .padding(.horizontal, widthClass.pagePadding)
                        .padding(.vertical, 22)
                        .frame(maxWidth: .infinity)
                }
            }
            .onAppear { model.openGroup(group.id) }
        } else if model.isSearching {
            EmptyState(symbol: "magnifyingglass", title: "No matches", message: "No identical copies match “\(model.searchText)”.")
        } else {
            EmptyState(symbol: Icon.check, title: "No identical copies left", message: "Everything here has been handled.")
        }
    }
}

private struct GroupDetail: View {
    @Environment(AppModel.self) private var model
    let group: DuplicateGroup
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        let keeper = model.keeper(for: group)
        VStack(alignment: .leading, spacing: 14) {
            AdaptiveStack(alignment: .top) {
                HStack(spacing: 12) {
                    FilePreview(file: group.keeperRecord, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.displayName).font(.system(size: 19, weight: .bold)).tracking(-0.2)
                        Muted("\(group.copies.count) identical copies · \(Fmt.bytes(group.eachSize)) each", size: 13)
                    }
                }
                Spacer(minLength: 0)
                Pill(text: "Verified identical", style: .ok)
            }
            if group.warnings.contains(.metadataDiffers) {
                Note(text: "The contents match, but Finder tags or other details differ between copies. Nothing is selected for you.")
            }
            if group.warnings.contains(.spansVolumes) {
                Note(text: "Copies are on \(group.volumeNames.joined(separator: " and ")). One copy stays on each drive unless you tick it.")
            }
            SectionLabel(text: "Choose which copy stays")
            VStack(spacing: 0) {
                ForEach(Array(group.copies.enumerated()), id: \.element.id) { index, copy in
                    CopyRow(group: group, copy: copy, isKeeper: copy.path == keeper)
                    if index < group.copies.count - 1 { Divider().overlay(Palette.line) }
                }
            }
            .cardList()
            Muted("Every byte was compared, and the copy you keep is checked again before anything moves.")
            HStack {
                Button("Previous") { model.advanceGroup(by: -1) }.disabled(isFirst)
                Spacer()
                Button(isLast ? "Finish Review" : "Next Group") { model.advanceGroup(by: 1) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct CopyRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass
    let group: DuplicateGroup
    let copy: FileRecord
    let isKeeper: Bool

    var body: some View {
        let compact = widthClass == .compact
        HStack(alignment: compact ? .top : .center, spacing: 11) {
            Button {
                model.chooseKeeper(copy.path, in: group)
            } label: {
                Image(systemName: isKeeper ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(isKeeper ? Palette.accent : Palette.text3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Keep this copy")
            .accessibilityAddTraits(isKeeper ? .isSelected : [])
            VStack(alignment: .leading, spacing: 2) {
                Text(Fmt.path(copy.path)).font(.system(size: 12)).lineLimit(1).truncationMode(.head)
                    .help(copy.path)
                Muted("\(copy.volumeName) · Modified \(Fmt.date(copy.snapshot.modified))").lineLimit(1)
                if compact { decision.padding(.top, 4) }
            }
            Spacer(minLength: 8)
            if !compact { decision }
            QuickLookButton(path: copy.path)
            RevealButton(path: copy.path)
        }
        .padding(.horizontal, compact ? 14 : 16)
        .padding(.vertical, 9)
        .frame(minHeight: 58)
        .background(isKeeper ? Palette.okBackground : .clear)
        .contextMenu { FileContextMenu(path: copy.path) }
    }

    @ViewBuilder
    var decision: some View {
        if isKeeper {
            Pill(text: "Stays", style: .ok)
        } else {
            Toggle("Move to Trash", isOn: Binding(get: { model.isInPlan(model.duplicateItemID(group, copy)) },
                                                   set: { model.setCopy(copy, in: group, toTrash: $0) }))
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
        }
    }
}

private extension DuplicateGroup {
    /// The copy whose name the group shows; every copy has the same contents.
    var keeperRecord: FileRecord { copies.first { $0.path == suggestedKeeper } ?? copies[0] }
}

/// Folders whose every file is a verified copy of the other folder's. Never selected for you.
private struct FolderCopiesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let pairs = model.folderPairs
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(pairs) { pair in FolderPairCard(pair: pair) }
                if pairs.isEmpty {
                    EmptyState(symbol: Icon.check, title: model.isSearching ? "No matches" : "No folder copies left",
                               message: model.isSearching ? "No folder copies match “\(model.searchText)”." : "Everything here has been handled.")
                }
                Muted("Both folders hold the same names in the same places, and every file was compared byte for byte. Before anything moves, each file is compared with its twin again; the folder goes last, once it is empty.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: widthClass == .wide ? 1000 : 720)
            .padding(.horizontal, widthClass.pagePadding)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct FolderPairCard: View {
    @Environment(AppModel.self) private var model
    let pair: DuplicateFolderPair

    var body: some View {
        let keeper = model.folderKeeper(pair)
        let inPlan = model.isInPlan(model.folderItemID(pair))
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: Icon.folder).foregroundStyle(Palette.accent)
                Text(pair.name).font(.system(size: 14, weight: .semibold))
                Muted("\(Fmt.count("^[\(pair.files.count) file](inflect: true)")) · \(Fmt.bytes(pair.totalSize)) each")
                Spacer()
                Pill(text: "Verified identical", style: .ok)
            }
            VStack(spacing: 0) {
                ForEach([pair.a, pair.b], id: \.self) { path in
                    HStack(spacing: 10) {
                        Button { model.chooseFolderKeeper(path, in: pair) } label: {
                            Image(systemName: keeper == path ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(keeper == path ? Palette.accent : Palette.text3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Keep this folder")
                        .accessibilityAddTraits(keeper == path ? .isSelected : [])
                        Text(Fmt.path(path)).font(.system(size: 12)).lineLimit(1).truncationMode(.head).help(path)
                        Spacer(minLength: 8)
                        if keeper == path {
                            Pill(text: "Stays", style: .ok)
                        } else {
                            Toggle("Move to Trash", isOn: Binding(get: { inPlan }, set: { model.setFolderCopy(pair, inPlan: $0) }))
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12))
                        }
                        RevealButton(path: path)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(keeper == path ? Palette.okBackground : .clear)
                    .contextMenu { FileContextMenu(path: path, excludeFolder: path, opensFile: false) }
                    if path == pair.a { Divider().overlay(Palette.line) }
                }
            }
            .cardList()
        }
        .padding(14)
        .card()
    }
}
