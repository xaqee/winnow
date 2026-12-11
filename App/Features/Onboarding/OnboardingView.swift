import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack {
                Group {
                    if model.onboardingStep == 0 {
                        WelcomeStep()
                    } else {
                        FolderStep()
                    }
                }
                .frame(width: 520)
                .padding(.vertical, 40)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            .frame(maxWidth: .infinity, minHeight: 560)
        }
        .scrollBounceBehavior(.basedOnSize)
        .animation(.easeOut(duration: 0.22), value: model.onboardingStep)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { ThemeToggle() }
        }
        .navigationTitle("")
    }
}

private struct WelcomeStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            BrandMark(size: 52)
            Text("Welcome to Mac Cleaner")
                .font(.system(size: 27, weight: .bold))
                .tracking(-0.4)
            Text("See what fills your Mac, understand it in plain language, and choose what goes.")
                .font(.system(size: 15))
                .foregroundStyle(Palette.text2)
            VStack(spacing: 0) {
                Promise(icon: Icon.lock, title: "Private by design", detail: "Scans and AI run on this Mac. Nothing is uploaded.")
                Divider().overlay(Palette.line)
                Promise(icon: Icon.shield, title: "You stay in charge", detail: "Scanning only reads. Nothing changes without your approval.")
                Divider().overlay(Palette.line)
                Promise(icon: Icon.restore, title: "Easy to undo", detail: "Files go to Trash, so you can put them back.")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .card()
            HStack {
                StepDots(current: 0)
                Spacer()
                Button("Continue") { model.onboardingStep = 1 }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct Promise: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Palette.accent).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Muted(verbatim: detail)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}

private struct FolderStep: View {
    @Environment(AppModel.self) private var model
    @State private var naming = false
    @State private var presetName = ""

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Where should we look?")
                    .font(.system(size: 27, weight: .bold))
                    .tracking(-0.4)
                Spacer()
                presetMenu
            }
            Muted("Choose folders now and change them any time, or drop folders here. Full Disk Access is not needed.", size: 13)

            VStack(spacing: 0) {
                ForEach(model.folders) { folder in
                    FolderRow(folder: folder)
                    Divider().overlay(Palette.line)
                }
                Toggle(isOn: $model.includeAppCaches) {
                    HStack(spacing: 10) {
                        Image(systemName: Icon.caches).foregroundStyle(Palette.accent).frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("App caches and developer files")
                            Muted("Known cache locations and app-named caches in ~/Library, measured by reviewed rules")
                        }
                        Spacer()
                    }
                }
                .toggleStyle(.checkbox)
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                Divider().overlay(Palette.line)
                Button {
                    model.addFolders()
                } label: {
                    Label("Add folder or drive", systemImage: Icon.plus)
                        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.accent)
                .padding(.horizontal, 14)
            }
            .cardList()

            Toggle(isOn: $model.contentAnalysis) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Understand what is inside files").font(.system(size: 13, weight: .semibold))
                    Muted("Enables sorting and similar-file checks. Runs on this Mac.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.checkbox)
            .padding(.horizontal, 14)
            .frame(minHeight: 58)
            .card()

            HStack {
                StepDots(current: 1)
                Spacer()
                if model.core != nil || UserDefaults.standard.bool(forKey: "onboarded") {
                    Button("Cancel") { model.cancelNewScan() }
                        .controlSize(.large)
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button("Back") { model.onboardingStep = 0 }
                        .controlSize(.large)
                }
                Button("Start Scan") { model.startScan() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!model.canStartScan)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

extension FolderStep {
    /// Presets only choose folders and switches; the scan itself still starts from this screen.
    var presetMenu: some View {
        Menu {
            Section("Built In") {
                ForEach(model.builtInPresets) { preset in
                    Button(preset.name) { model.applyPreset(preset) }.disabled(preset.folders.isEmpty)
                }
            }
            if !model.presets.isEmpty {
                Section("Saved") {
                    ForEach(model.presets) { preset in
                        Button(preset.name) { model.applyPreset(preset) }
                    }
                }
            }
            Divider()
            Button("Save Current Choices…") {
                presetName = ""
                naming = true
            }
            .disabled(!model.canStartScan)
            if !model.presets.isEmpty {
                Menu("Delete") {
                    ForEach(model.presets) { preset in
                        Button(preset.name, role: .destructive) { model.deletePreset(preset) }
                    }
                }
            }
        } label: {
            Label("Presets", systemImage: "square.stack")
        }
        .fixedSize()
        .alert("Save Preset", isPresented: $naming) {
            TextField("Name", text: $presetName)
            Button("Save") { model.saveCurrentAsPreset(named: presetName) }
                .disabled(presetName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the chosen folders and switches, not any results.")
        }
    }
}

private struct FolderRow: View {
    @Environment(AppModel.self) private var model
    let folder: FolderChoice

    var body: some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { folder.isOn }, set: { _ in model.toggleFolder(folder.id) })) {
                HStack(spacing: 10) {
                    Image(systemName: folder.isVolume ? Icon.disk : Icon.folder).foregroundStyle(Palette.accent).frame(width: 18)
                    Text(folder.name)
                    Spacer()
                    Muted(verbatim: Fmt.path(folder.path))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .toggleStyle(.checkbox)
            if folder.isCustom {
                Button("Remove") { model.removeFolder(folder.id) }
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 42)
    }
}

private struct StepDots: View {
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<2) { index in
                Circle().fill(index == current ? Palette.accent : Palette.line).frame(width: 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(current + 1) of 2")
    }
}
