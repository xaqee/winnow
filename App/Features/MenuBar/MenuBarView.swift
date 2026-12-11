import SwiftUI

/// Capacity summary in the menu bar. Opt-in, reads volume capacity only, never cleans.
struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let volume = model.volume
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                BrandMark(size: 22)
                Text(volume.name).font(.system(size: 13, weight: .semibold))
                Spacer()
                if volume.isLow { Pill(text: "Low", style: .warn) }
            }
            ProgressBar(fraction: volume.usedFraction, height: 6, tint: volume.isLow ? Palette.warn : Palette.accent)
            Muted("\(Fmt.bytes(volume.availableCapacity)) free of \(Fmt.bytes(volume.totalCapacity))")
            if model.trashWaitingSize > 0 {
                Muted("\(Fmt.bytes(model.trashWaitingSize)) from cleanups is in Trash")
            }
            Divider()
            Button("Open Mac Cleaner") { open() }
            Button("New Scan…") {
                open()
                model.beginNewScan()
            }
            .disabled(model.stage == .scanning)
            Menu("Scan with Preset") {
                ForEach(model.builtInPresets.filter { !$0.folders.isEmpty } + model.presets) { preset in
                    Button(preset.name) {
                        open()
                        model.scanWithPreset(preset)
                    }
                }
            }
            .disabled(model.stage == .scanning)
            Divider()
            Button("About Mac Cleaner") {
                openWindow(id: "about")
                NSApp.activate()
            }
            Button("Quit Mac Cleaner") { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        .padding(14)
        .frame(width: 260)
        .onAppear { model.refreshVolume() }
    }

    func open() {
        openWindow(id: "main")
        NSApp.activate()
    }
}
