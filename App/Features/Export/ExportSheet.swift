import ScanEngine
import SwiftUI
import UniformTypeIdentifiers

/// User-initiated report of what was found. Written only where the user chooses; paths are left out
/// unless the user asks for them.
struct ExportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var options = ExportOptions()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Export Findings").font(.system(size: 17, weight: .bold))
            Picker("Format", selection: $options.format) {
                Text("CSV (spreadsheet)").tag(ExportOptions.Format.csv)
                Text("JSON").tag(ExportOptions.Format.json)
            }
            .pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "Include")
                ForEach(ExportOptions.Section.allCases, id: \.self) { section in
                    Toggle(section.title, isOn: Binding(get: { options.sections.contains(section) },
                                                        set: { if $0 { options.sections.insert(section) } else { options.sections.remove(section) } }))
                        .toggleStyle(.checkbox)
                }
            }
            Toggle(isOn: $options.includePaths) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Include full folder paths")
                    Muted("Off: file names and the scanned location’s name only. Paths can reveal personal details, so check before sharing.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.checkbox)
            Muted("Exports are written only where you choose. Nothing is uploaded.")
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Export…") {
                    if model.exportFindings(options) { dismiss() }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(options.sections.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 440)
    }
}

extension AppModel {
    /// Builds the report and asks where to save it. Returns whether a file was written.
    func exportFindings(_ options: ExportOptions) -> Bool {
        let source = ExportSource(core: core, content: content, largeFiles: largeFiles, projectArtifacts: projectArtifacts, history: history,
                                  home: services.home)
        let rows = FindingsExport.rows(source, options: options)
        let data: Data
        do {
            data = options.format == .csv ? Data(FindingsExport.csv(rows).utf8) : try FindingsExport.json(rows, options: options)
        } catch {
            showToast("The report could not be prepared.")
            return false
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [options.format == .csv ? .commaSeparatedText : .json]
        panel.nameFieldStringValue = "Mac Cleaner Findings \(Date().formatted(.iso8601.year().month().day())).\(options.format.rawValue)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try data.write(to: url, options: .atomic)
            showToast("Exported \(Fmt.count("^[\(rows.count) row](inflect: true)"))")
            return true
        } catch {
            showToast("Could not save the report: \(error.localizedDescription)")
            return false
        }
    }
}
