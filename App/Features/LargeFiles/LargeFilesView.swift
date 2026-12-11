import Domain
import SwiftUI

/// One table row. Values are copied out of the record so columns can sort on them.
struct LargeFileRow: Identifiable {
    let file: FileRecord
    let name: String
    let size: Int64
    let modified: Date
    let kind: String
    let folder: String
    var id: String { file.path }

    init(_ file: FileRecord) {
        self.file = file
        name = file.name
        size = file.size
        modified = file.snapshot.modified
        kind = LargeFileCriteria.Kind.of(extension: file.fileExtension).title
        folder = Fmt.parent(file.path)
    }
}

struct LargeFilesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass
    @State private var sortOrder = [KeyPathComparator(\LargeFileRow.size, order: .reverse)]
    @State private var selection = Set<String>()
    @State private var showingRules = false

    var body: some View {
        @Bindable var model = model
        let source = model.largeSegment == .large ? model.largeFiles : model.downloadFiles
        let rows = source.filter { model.matchesSearch($0.path) }.map(LargeFileRow.init).sorted(using: sortOrder)
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveStack {
                Picker("Kind", selection: $model.largeSegment) {
                    Text("Large and Old").tag(LargeSegment.large)
                    Text("Installers and Archives").tag(LargeSegment.downloads)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                if model.largeSegment == .large {
                    Button {
                        showingRules = true
                    } label: {
                        Label("Rules", systemImage: "slider.horizontal.3")
                    }
                    .help("Choose which sizes, ages and kinds are listed")
                    .popover(isPresented: $showingRules, arrowEdge: .bottom) { LargeFileRulesEditor() }
                }
                Spacer(minLength: 0)
                Muted("\(Fmt.count("^[\(rows.count) file](inflect: true)")) · \(Fmt.bytes(rows.reduce(0) { $0 + $1.size }))")
            }
            if model.largeSegment == .large {
                Muted("Listing files \(model.largeCriteria.summary).").lineLimit(2)
            }
            table(rows)
                .frame(minHeight: 240, maxHeight: .infinity)
            AdaptiveStack {
                if selection.isEmpty {
                    Muted(model.largeSegment == .large ? "Age alone does not mean a file is unused. Nothing here is selected for you."
                          : "Installers are usually safe to remove once the app is installed. Check archives were extracted first.")
                } else {
                    selectionActions(rows)
                }
                Spacer(minLength: 0)
                Button(model.reviewed.contains(.largeFiles) ? "Back to Overview" : "Finish Review") { model.finishReview(.largeFiles) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: widthClass.contentMaxWidth)
        .padding(.horizontal, widthClass.pagePadding)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: model.largeSegment) { selection = [] }
    }

    func table(_ rows: [LargeFileRow]) -> some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("") { row in
                let item = model.fileItem(row.file)
                Toggle("Add \(row.name) to plan", isOn: Binding(get: { model.isInPlan(item.id) }, set: { model.setInPlan(item, $0) }))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
            }
            .width(22)
            TableColumn("Name", value: \.name) { row in
                HStack(spacing: 8) {
                    FilePreview(file: row.file, size: 22, opensQuickLook: false)
                    Text(row.name).lineLimit(1).truncationMode(.middle)
                }
                // Table rows are hosted separately and can be laid out during a window resize
                // without the window's environment, so the model is passed in again.
                .environment(model)
            }
            .width(min: 160, ideal: 260)
            TableColumn("Size", value: \.size) { row in
                Text(Fmt.bytes(row.size)).monospacedDigit().fontWeight(.semibold)
            }
            .width(min: 64, ideal: 80)
            TableColumn("Modified", value: \.modified) { row in
                Text(Fmt.relative(row.modified)).foregroundStyle(Palette.text2)
            }
            .width(min: 80, ideal: 110)
            TableColumn("Kind", value: \.kind) { row in
                Text(row.kind).foregroundStyle(Palette.text2)
            }
            .width(min: 60, ideal: 90)
            TableColumn("Folder", value: \.folder) { row in
                Text(row.folder).foregroundStyle(Palette.text2).lineLimit(1).truncationMode(.middle)
            }
            .width(min: 100, ideal: 220)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .scrollContentBackground(.hidden)
        .contextMenu(forSelectionType: String.self) { ids in
            menu(for: ids, rows: rows).environment(model)
        } primaryAction: { ids in
            if let id = ids.first { model.quickLook(id) }
        }
        .overlay {
            if rows.isEmpty {
                Muted(verbatim: emptyMessage).padding(16).multilineTextAlignment(.center)
            }
        }
        .cardList()
    }

    @ViewBuilder
    func menu(for ids: Set<String>, rows: [LargeFileRow]) -> some View {
        let files = rows.filter { ids.contains($0.id) }.map(\.file)
        if files.count == 1, let file = files.first {
            FileContextMenu(path: file.path, item: model.fileItem(file))
        } else if files.count > 1 {
            Button("Add \(files.count) Files to Plan") { files.forEach { model.addToPlan(model.fileItem($0)) } }
            Button("Remove \(files.count) Files from Plan") { files.forEach { model.removeFromPlan(model.fileItem($0).id) } }
            Divider()
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting(files.map(\.url)) }
        }
    }

    func selectionActions(_ rows: [LargeFileRow]) -> some View {
        let files = rows.filter { selection.contains($0.id) }.map(\.file)
        let inPlan = files.filter { model.isInPlan(model.fileItem($0).id) }.count
        return HStack(spacing: 8) {
            Muted("\(files.count) selected · \(Fmt.bytes(files.reduce(0) { $0 + $1.size }))")
            Button("Add to Plan") { files.forEach { model.addToPlan(model.fileItem($0)) } }
                .disabled(inPlan == files.count)
            Button("Remove from Plan") { files.forEach { model.removeFromPlan(model.fileItem($0).id) } }
                .disabled(inPlan == 0)
        }
    }

    var emptyMessage: String {
        if model.isSearching { return String(localized: "No files match “\(model.searchText)”.") }
        return model.largeSegment == .large ? String(localized: "No files \(model.largeCriteria.summary).") : String(localized: "No installers or archives in Downloads.")
    }
}

/// Size, age and kind rules for the Large and Old list.
private struct LargeFileRulesEditor: View {
    @Environment(AppModel.self) private var model

    static let sizes: [Int64] = [50_000_000, 100_000_000, 250_000_000, 500_000_000, 1_000_000_000, 5_000_000_000]
    static let oldSizes: [Int64] = [5_000_000, 10_000_000, 20_000_000, 50_000_000, 100_000_000]
    static let ages = [180, 365, 730, 1_095]

    var body: some View {
        @Bindable var model = model
        Form {
            Picker("List files over", selection: $model.largeCriteria.minimumSize) {
                ForEach(Self.sizes, id: \.self) { Text(Fmt.bytes($0)).tag($0) }
            }
            Toggle("Also list older files", isOn: $model.largeCriteria.includeOld)
            if model.largeCriteria.includeOld {
                Picker("Over", selection: $model.largeCriteria.oldMinimumSize) {
                    ForEach(Self.oldSizes, id: \.self) { Text(Fmt.bytes($0)).tag($0) }
                }
                Picker("Unchanged for", selection: $model.largeCriteria.oldAfterDays) {
                    ForEach(Self.ages, id: \.self) { days in
                        Text(days < 365 ? "\(days / 30) months" : days == 365 ? "1 year" : "\(days / 365) years").tag(days)
                    }
                }
            }
            Section("Kinds") {
                ForEach(LargeFileCriteria.Kind.allCases, id: \.self) { kind in
                    Toggle(kind.title, isOn: Binding(
                        get: { model.largeCriteria.kinds.isEmpty || model.largeCriteria.kinds.contains(kind) },
                        set: { on in
                            var kinds = model.largeCriteria.kinds.isEmpty ? Set(LargeFileCriteria.Kind.allCases) : model.largeCriteria.kinds
                            if on { kinds.insert(kind) } else { kinds.remove(kind) }
                            // Every kind on, or none left, both mean "everything".
                            model.largeCriteria.kinds = kinds.count == LargeFileCriteria.Kind.allCases.count || kinds.isEmpty ? [] : kinds
                        }
                    ))
                }
            }
            HStack {
                Spacer()
                Button("Restore Defaults") { model.largeCriteria = .standard }
                    .disabled(model.largeCriteria == .standard)
            }
        }
        .formStyle(.grouped)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
    }
}
