import Domain
import SwiftUI

struct MainShell: View {
    @Environment(AppModel.self) private var model
    @State private var widthClass = WidthClass.regular

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 210, ideal: 224, max: 280)
        } detail: {
            detail
                .environment(\.widthClass, widthClass)
                // A zero minimum keeps a screen that is too wide from forcing the split view
                // into a layout loop; screens reflow for compact widths instead.
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: WidthClass.self) { WidthClass(width: $0.size.width) } action: { widthClass = $0 }
                .background { WindowBackdrop().ignoresSafeArea() }
                .navigationTitle(model.screen.title)
                .navigationSubtitle(subtitle)
                .toolbar { toolbar }
                .searchable(text: $model.searchText, placement: .toolbar, prompt: "Search names and folders")
                .inspector(isPresented: $model.trayOpen) {
                    PlanTray()
                        .inspectorColumnWidth(min: 260, ideal: 286, max: 360)
                }
        }
    }

    var subtitle: String {
        if model.screen == .overview {
            guard let core = model.core else { return String(localized: "Ready to scan") }
            var scanned = String(localized: "Scanned \(Fmt.count("^[\(core.roots.count) location](inflect: true)")) \(Fmt.relative(core.finishedAt))")
            if core.wasStopped { scanned += String(localized: " · incomplete") }
            if !model.staleRoots.isEmpty { scanned += String(localized: " · \(model.staleRoots.count) changed") }
            return scanned
        }
        return model.screen.subtitle
    }

    @ViewBuilder
    var detail: some View {
        if model.core == nil && model.screen != .history && model.screen != .apps {
            ReadyView()
        } else {
            switch model.screen {
            case .overview: OverviewView()
            case .explorer: ExplorerView()
            case .duplicates: DuplicatesView()
            case .similar: NearDuplicatesView()
            case .categories: CategoriesView()
            case .caches: CachesView()
            case .largeFiles: LargeFilesView()
            case .history: HistoryView()
            case .apps: ApplicationsView()
            case .developer: DeveloperView()
            }
        }
    }

    /// Toolbar items share Liquid Glass backgrounds by group: the plan action on its own, tinted once
    /// there is something to review, then the view controls together.
    @ToolbarContentBuilder
    var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) { PlanToolbarButton() }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            ThemeToggle()
            Button {
                model.trayOpen.toggle()
            } label: {
                Image(systemName: Icon.tray)
            }
            .help(model.trayOpen ? "Hide cleanup plan" : "Show cleanup plan")
            .accessibilityLabel(model.trayOpen ? "Hide cleanup plan" : "Show cleanup plan")
        }
    }
}

/// Opens the plan review. A prominent (tinted) toolbar button once the plan has items.
private struct PlanToolbarButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let button = Button {
            model.openPlan()
        } label: {
            Label(model.plan.isEmpty ? "Plan" : "Plan · \(model.plan.count)", systemImage: Icon.trash)
                .labelStyle(.titleAndIcon)
        }
        .help("Review the cleanup plan")
        if model.plan.isEmpty {
            button.disabled(true)
        } else {
            button.buttonStyle(.borderedProminent)
        }
    }
}

private struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let selection = Binding<Screen?>(get: { model.screen }, set: { if let screen = $0 { model.go(screen) } })
        List(selection: selection) {
            HStack(spacing: 9) {
                BrandMark()
                Text("Mac Cleaner").font(.system(size: 13, weight: .semibold))
            }
            .padding(.bottom, 6)
            .selectionDisabled()

            ForEach([Screen.overview, .explorer], id: \.self) { screen in
                Label(screen.title, systemImage: screen.icon).tag(screen)
                    .disabled(model.core == nil && screen != .overview)
            }
            Section("Review") {
                ForEach([Screen.duplicates, .similar, .categories, .caches, .largeFiles], id: \.self) { screen in
                    reviewRow(screen)
                }
            }
            Section("More") {
                HStack {
                    Label(Screen.apps.title, systemImage: Screen.apps.icon)
                    Spacer()
                    let planned = model.plan.filter { $0.section == .apps }.count
                    if planned > 0 { Text(planned.formatted()).font(.system(size: 11)).foregroundStyle(Palette.text3).monospacedDigit() }
                }
                .tag(Screen.apps)
                HStack {
                    Label(Screen.developer.title, systemImage: Screen.developer.icon)
                    Spacer()
                    if !model.projectArtifacts.isEmpty {
                        Text(model.projectArtifacts.count.formatted()).font(.system(size: 11)).foregroundStyle(Palette.text3).monospacedDigit()
                    }
                }
                .tag(Screen.developer)
                .disabled(model.core == nil)
            }
            Section("Recovery") {
                Label(Screen.history.title, systemImage: Screen.history.icon).tag(Screen.history)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                VolumeCard()
                HStack {
                    Button {
                        model.beginNewScan()
                    } label: {
                        Label("New Scan", systemImage: "arrow.clockwise")
                    }
                    Spacer(minLength: 8)
                    Button {
                        openWindow(id: "about")
                    } label: {
                        Label("About", systemImage: "info.circle")
                    }
                    .help("About Mac Cleaner")
                }
                .font(.system(size: 12))
                .buttonStyle(.borderless)
                .foregroundStyle(Palette.text3)
                .padding(.horizontal, 4)
            }
            .padding(10)
        }
    }

    @ViewBuilder
    func reviewRow(_ screen: Screen) -> some View {
        let area = screen.area!
        let summary = model.summary(for: area)
        HStack {
            Label(screen.title, systemImage: screen.icon)
            Spacer()
            if model.reviewed.contains(area) {
                Image(systemName: Icon.check).font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.ok)
                    .accessibilityLabel("Reviewed")
            } else if let count = trailingCount(area), count > 0 {
                Text(count.formatted()).font(.system(size: 11)).foregroundStyle(Palette.text3).monospacedDigit()
            } else if area == .similar, model.isContentAnalyzing {
                ProgressView().controlSize(.mini)
            }
        }
        .tag(screen)
        .disabled(model.core == nil || !summary.isAvailable && area != .similar)
    }

    func trailingCount(_ area: ReviewArea) -> Int? {
        switch area {
        case .duplicates: model.duplicateGroups.count
        case .similar: model.nearPairs.filter(\.isActionable).count
        case .categories: model.pendingCategoryConfirmations
        case .caches: model.cacheFindings.filter(\.isSelectable).count
        case .largeFiles: model.largeFiles.count + model.downloadFiles.count
        }
    }
}

private struct VolumeCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let volume = model.volume
        VStack(alignment: .leading, spacing: 6) {
            Text(volume.name).font(.system(size: 12, weight: .semibold))
            ProgressBar(fraction: volume.usedFraction, height: 5, tint: volume.isLow ? Palette.warn : Palette.accent)
            Muted("\(Fmt.bytes(volume.availableCapacity)) free of \(Fmt.bytes(volume.totalCapacity))")
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inset()
        .accessibilityElement(children: .combine)
    }
}
