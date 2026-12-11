import Domain
import LocalModel
import NativeIntegration
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            MonitoringSettings().tabItem { Label("Reminders", systemImage: "bell") }
            ExclusionSettings().tabItem { Label("Exclusions", systemImage: "nosign") }
            DataSettings().tabItem { Label("Data", systemImage: "externaldrive") }
        }
        .frame(width: 540, height: 420)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Picker("Appearance", selection: $model.appearance) {
                ForEach(Appearance.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Show storage in the menu bar", isOn: $model.showInMenuBar)
            Toggle("Play intro animation at launch", isOn: $model.playIntro)
            Toggle("Understand what is inside files", isOn: $model.contentAnalysis)
            Text("Content understanding sorts files into categories and finds similar files. It runs on this Mac and never uploads anything.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle("Include app caches and developer files", isOn: $model.includeAppCaches)
            Toggle("Use Apple Intelligence on this Mac", isOn: $model.useLocalModel)
            Text(localModelNote).font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    var localModelNote: String {
        let base = String(localized: "Understands search phrases like “receipts from 2024” and explains labels in a sentence. Runs only on this Mac’s built-in model, never online. It never decides what to delete.")
        if let reason = model.modelAvailability.unavailableReason { return base + String(localized: " Not available now: ") + reason }
        return base
    }
}

private struct ExclusionSettings: View {
    @Environment(AppModel.self) private var model
    @State private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Excluded folders are never scanned and never cleaned, by any route.")
                .font(.callout)
                .foregroundStyle(.secondary)
            List(model.exclusions, id: \.self, selection: $selection) { path in
                Label(Fmt.path(path), systemImage: Icon.folder)
            }
            .listStyle(.bordered)
            HStack {
                Button {
                    let chosen = Finder.chooseFolders(message: "Choose folders Mac Cleaner should never scan or clean.")
                    model.exclusions = Array(Set(model.exclusions + chosen.map(\.path))).sorted()
                } label: {
                    Image(systemName: "plus")
                }
                .help("Add Excluded Folder")
                .accessibilityLabel("Add Excluded Folder")
                Button {
                    if let selection { model.exclusions.removeAll { $0 == selection } }
                    selection = nil
                } label: {
                    Image(systemName: "minus")
                }
                .help("Remove Excluded Folder")
                .accessibilityLabel("Remove Excluded Folder")
                .disabled(selection == nil)
                Spacer()
            }
        }
        .padding(20)
    }
}

private struct DataSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var confirmHistory = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                LabeledContent("Cleanup history") {
                    Button("Clear History…") { confirmHistory = true }
                }
                Text("Clearing history removes restore assistance. It does not empty Trash or change any files.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LabeledContent("Category corrections") {
                    Button("Clear Corrections") { model.clearCategoryCorrections() }
                }
                Picker("Keep cleanup history for", selection: $model.historyRetention) {
                    ForEach(HistoryRetention.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Text("Cleanups with anything still in Trash are kept until Trash is emptied, so they can be restored.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LabeledContent("Saved scan results") {
                    Button("Clear Saved Results") { model.clearSavedResults() }
                }
                LabeledContent("Free-space history") {
                    Button("Clear") { model.clearReadings() }
                }
                Text("Saved results let Mac Cleaner reopen your last scan. They hold names, sizes and fingerprints, never file contents.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Stored on this Mac") {
                    if let directory = model.services.storage?.directory {
                        Button("Show in Finder") { Finder.reveal([directory.path]) }
                    }
                }
                Text("Mac Cleaner keeps its history and your corrections locally. File contents, paths and results are never uploaded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LabeledContent("Privacy") {
                    Button("Privacy Policy") { openWindow(id: "privacy") }
                }
                LabeledContent("Help") {
                    Link("Contact Support", destination: AppInfo.supportURL)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Clear cleanup history?", isPresented: $confirmHistory) {
            Button("Clear History", role: .destructive) { model.clearHistory() }
        } message: {
            Text("You will no longer be able to restore earlier cleanups from Mac Cleaner. Items stay in Trash until you empty it.")
        }
    }
}

private struct MonitoringSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle("Warn me when free space is low", isOn: $model.lowSpaceAlerts)
                Picker("Warn below", selection: $model.lowSpaceThreshold) {
                    ForEach(LowSpaceAlertPolicy.choices, id: \.self) { Text(Fmt.bytes($0)).tag($0) }
                }
                .disabled(!model.lowSpaceAlerts)
                Picker("Remind me to scan", selection: $model.reminderInterval) {
                    ForEach(ScanReminderInterval.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Text("Checked while Mac Cleaner is open, including from the menu bar. Notifications only open the app; nothing is scanned or removed by itself.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.notificationsDenied {
                    LabeledContent("Notifications are off for Mac Cleaner") {
                        Button("Open Notification Settings") { Notifier.openSettings() }
                    }
                }
            }
            Section {
                Toggle("Open Mac Cleaner at login", isOn: Binding(get: { model.loginItemState == .on || model.loginItemState == .needsApproval },
                                                                set: { model.setLaunchAtLogin($0) }))
                    .disabled(model.loginItemState == .unavailable)
                if model.loginItemState == .needsApproval {
                    LabeledContent("Waiting for your approval") {
                        Button("Open Login Items") { LoginItem.openSettings() }
                    }
                }
                Text("With the menu bar item on, Mac Cleaner starts quietly in the menu bar and keeps running when you close its window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { model.loginItemState = LoginItem.state }
    }
}
