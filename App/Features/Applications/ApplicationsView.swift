import CleanupRules
import Domain
import SwiftUI

struct ApplicationsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 14) {
            AdaptiveStack {
                Picker("Show", selection: $model.appSegment) {
                    Text("Installed Apps").tag(AppSegment.installed)
                    Text("Leftovers").tag(AppSegment.leftovers)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 0)
                if model.appsLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Muted(model.appSegment == .installed ? "\(Fmt.count("^[\(model.apps.count) app](inflect: true)")) you can review"
                          : "\(Fmt.count("^[\(model.leftovers.count) item](inflect: true)")) · \(Fmt.bytes(model.leftoverSize))")
                    Button { model.loadApps() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless)
                        .help("Look at installed apps again")
                }
            }
            if !model.appsLoaded {
                EmptyState(symbol: Icon.apps, title: "Looking at your apps",
                           message: "Reading app names and sizes in Applications. Apps are never opened.")
            } else if model.appSegment == .installed {
                InstalledAppsPane()
            } else {
                LeftoversPane()
            }
        }
        .frame(maxWidth: widthClass.contentMaxWidth)
        .padding(.horizontal, widthClass.pagePadding)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task { if !model.appsLoaded { model.loadApps() } }
    }
}

private struct InstalledAppsPane: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let apps = model.visibleApps
        let layout = widthClass == .compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        layout {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(apps) { app in AppListRow(app: app) }
                    if apps.isEmpty {
                        Muted(model.isSearching ? "No apps match “\(model.searchText)”." : "No apps from other developers in Applications.")
                            .padding(14)
                    }
                }
                .padding(6)
            }
            .frame(width: widthClass == .compact ? nil : (widthClass == .wide ? 340 : 280))
            .frame(maxHeight: widthClass == .compact ? 260 : .infinity)
            .cardList()
            ScrollView {
                if let app = model.selectedApp {
                    AppDetail(app: app)
                } else {
                    Muted("Choose an app to see what it keeps on this Mac.").padding(20)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct AppListRow: View {
    @Environment(AppModel.self) private var model
    let app: InstalledApp

    var body: some View {
        let selected = model.selectedAppID == app.id
        Button {
            model.selectedAppID = app.id
        } label: {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 28, height: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name).font(.system(size: 13)).lineLimit(1)
                    Muted(app.lastUsed.map { "Opened \(Fmt.relative($0))" } ?? "Last opened unknown", size: 11)
                }
                Spacer(minLength: 6)
                if model.isInPlan(model.appItemID(app)) {
                    Image(systemName: Icon.trash).font(.system(size: 11)).foregroundStyle(Palette.accent).accessibilityLabel("In plan")
                } else if !app.isRemovable {
                    Image(systemName: Icon.lock).font(.system(size: 11)).foregroundStyle(Palette.text3).accessibilityLabel("Cannot be removed here")
                }
                Text(Fmt.bytes(app.totalSize)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(selected ? Palette.selection : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu { FileContextMenu(path: app.path, opensFile: false) }
    }
}

private struct AppDetail: View {
    @Environment(AppModel.self) private var model
    let app: InstalledApp

    var body: some View {
        let inPlan = model.isInPlan(model.appItemID(app))
        let running = model.isRunning([app.bundleID])
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 52, height: 52)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.system(size: 19, weight: .bold))
                    Muted(verbatim: [app.version.map { String(localized: "Version \($0)") }, app.isAppStore ? String(localized: "App Store") : nil,
                                     String(localized: "\(Fmt.bytes(app.totalSize)) in all")]
                        .compactMap { $0 }.joined(separator: " · "))
                }
                Spacer(minLength: 0)
                RevealButton(path: app.path)
            }
            ForEach(app.blockers, id: \.self) { Note(verbatim: $0) }
            if app.isRemovable {
                if running {
                    HStack {
                        Note(text: "\(app.name) is open. It is skipped while it runs.")
                        Button("Quit \(app.name)") { model.quitOwner([app.bundleID], name: app.name) }
                    }
                }
                Toggle(isOn: Binding(get: { inPlan }, set: { model.setAppInPlan(app, $0) })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Move \(app.name) to Trash").font(.system(size: 13, weight: .semibold))
                        Muted("With the items ticked below. You can put everything back from History while it is in Trash.")
                    }
                }
                .toggleStyle(.checkbox)
                .padding(14)
                .card()
            }
            group(.appBundle, rows: [AnyView(bundleRow)])
            group(.appOwned, rows: app.related.filter { $0.group == .appOwned }.map { AnyView(RelatedRow(app: app, item: $0)) })
            group(.appData, rows: app.related.filter { $0.group == .appData }.map { AnyView(RelatedRow(app: app, item: $0)) })
            Muted("Only files named exactly by \(app.bundleID) are listed. Shared containers and files other apps use stay. Registrations, licenses and background services are not restored if you put the app back.")
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }

    var bundleRow: some View {
        HStack(spacing: 10) {
            Image(systemName: Icon.apps).frame(width: 16).foregroundStyle(Palette.text3)
            VStack(alignment: .leading, spacing: 1) {
                Text(PathPolicy.lastComponent(app.path)).font(.system(size: 12))
                Muted(verbatim: Fmt.parent(app.path), size: 11)
            }
            Spacer()
            Text(Fmt.bytes(app.bundleSize)).font(.system(size: 12)).monospacedDigit()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 40)
    }

    @ViewBuilder
    func group(_ group: AppRelatedGroup, rows: [AnyView]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(verbatim: group.title)
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        row
                        if index < rows.count - 1 { Divider().overlay(Palette.line) }
                    }
                }
                .cardList()
                if group == .appData {
                    Muted("May hold documents, libraries or account data. Never chosen for you.", size: 11)
                }
            }
        }
    }
}

private struct RelatedRow: View {
    @Environment(AppModel.self) private var model
    let app: InstalledApp
    let item: AppRelatedItem

    var body: some View {
        HStack(spacing: 10) {
            if app.isRemovable {
                Toggle("Include \(item.name)", isOn: Binding(get: { model.includes(for: app).contains(item.path) },
                                                            set: { model.setRelated(item.path, of: app, included: $0) }))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.explanation).font(.system(size: 12))
                Muted(verbatim: Fmt.path(item.path), size: 11).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(Fmt.bytes(item.allocatedSize)).font(.system(size: 12)).monospacedDigit()
            RevealButton(path: item.path)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .contextMenu { FileContextMenu(path: item.path, opensFile: false) }
    }
}

private struct LeftoversPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let rows = model.leftovers.filter { model.matchesSearch($0.path) }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Note(text: "No installed app has these names. They may be left from apps you removed, or belong to a helper or an app on a disconnected drive. Mac Cleaner only lists them; look in Finder before removing anything.", style: .calm, icon: "info.circle")
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 10) {
                            Image(systemName: Icon.lock).font(.system(size: 11)).foregroundStyle(Palette.text3).frame(width: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.bundleID).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                                Muted(verbatim: "\(item.kind) · \(Fmt.parent(item.path))" + (item.modified.map { String(localized: " · Changed \(Fmt.relative($0))") } ?? ""), size: 11)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            Text(Fmt.bytes(item.allocatedSize)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            RevealButton(path: item.path)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .contextMenu { FileContextMenu(path: item.path, opensFile: false) }
                        if index < rows.count - 1 { Divider().overlay(Palette.line) }
                    }
                    if rows.isEmpty {
                        Muted(model.isSearching ? "Nothing matches “\(model.searchText)”." : "Nothing left behind by removed apps.").padding(14)
                    }
                }
                .cardList()
            }
        }
    }
}
