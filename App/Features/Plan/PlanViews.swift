import CleanupExecution
import Domain
import NativeIntegration
import SwiftUI

struct PlanTray: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Cleanup plan").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if !model.plan.isEmpty { Muted(verbatim: Fmt.count("^[\(model.plan.count) item](inflect: true)")) }
                }
                if model.plan.isEmpty {
                    Muted("Nothing chosen yet. Items appear here as you review them.")
                }
                ForEach(model.planGroups) { group in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(group.section.title).font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Text(Fmt.bytes(group.size)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        }
                        ForEach(group.items) { item in
                            HStack(spacing: 6) {
                                Text(item.title).font(.system(size: 12)).foregroundStyle(Palette.text2).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 4)
                                Muted(verbatim: Fmt.bytes(item.logicalSize), size: 11)
                                Button {
                                    model.removeFromPlan(item.id)
                                } label: {
                                    Image(systemName: Icon.close).font(.system(size: 9, weight: .bold))
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove \(item.title) from plan")
                            }
                            .frame(minHeight: 26)
                            .help(item.subtitle)
                        }
                    }
                }
                if !model.plan.isEmpty || model.trashWaitingSize > 0 {
                    FreeSpaceMeter()
                        .padding(.top, 10)
                        .overlay(alignment: .top) { Divider().overlay(Palette.line) }
                }
                VStack(alignment: .leading, spacing: 7) {
                    step(1, "Choose what can go")
                    step(2, "Move it to Trash, where it can be restored")
                    step(3, "Empty Trash to free the space")
                }
                .padding(.top, 10)
                .overlay(alignment: .top) { Divider().overlay(Palette.line) }
            }
            .padding(16)
        }
        // The list scrolls under the action with the system's scroll edge effect instead of a divider.
        .safeAreaBar(edge: .bottom) {
            Button {
                model.openPlan()
            } label: {
                Text("Review Plan").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.plan.isEmpty)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .pane()
    }

    func step(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 8) {
            Text("\(number)")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 18, height: 18)
                .background(Palette.hover, in: Circle())
            Text(text).font(.system(size: 12)).foregroundStyle(Palette.text2)
        }
    }
}

private struct FreeSpaceMeter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let volume = model.volume
        let total = Double(max(1, volume.totalCapacity))
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Free after cleanup").font(.system(size: 12))
                Spacer()
                Text(Fmt.bytes(model.estimatedFreeAfter)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            }
            GeometryReader { geo in
                HStack(spacing: 2) {
                    Rectangle().fill(Palette.text3).frame(width: geo.size.width * Double(volume.availableCapacity) / total)
                    Rectangle().fill(LinearGradient(gradient: Brand.sweep, startPoint: .leading, endPoint: .trailing)).frame(width: geo.size.width * Double(model.planSize + model.trashWaitingSize) / total)
                    Spacer(minLength: 0)
                }
                .background(Palette.hover)
                .clipShape(Capsule())
            }
            .frame(height: 8)
            .accessibilityElement()
            .accessibilityLabel("\(Fmt.bytes(volume.availableCapacity)) free now, \(Fmt.bytes(model.estimatedFreeAfter)) estimated after cleanup")
            Muted("\(Fmt.bytes(volume.availableCapacity)) now. Estimate only.", size: 11)
        }
    }
}

struct PlanSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let count = model.movablePlanCount
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Move \(Fmt.count("^[\(model.plan.count) item](inflect: true)")) to Trash?").font(.system(size: 17, weight: .semibold))
                Muted("About \(Fmt.bytes(model.planSize)). They stay recoverable, and still use space, until you empty Trash.", size: 13)
            }
            .padding(20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let problem = model.services.journalProblem {
                        Note(verbatim: problem)
                    }
                    ForEach(model.blockedOwners, id: \.name) { owner in
                        HStack {
                            Text("\(owner.name) is open, so its files will be skipped.").font(.system(size: 12))
                            Spacer()
                            Button("Quit \(owner.name)") { model.quitOwner(owner.bundleIDs, name: owner.name) }.controlSize(.small)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Palette.warnBackground, in: RoundedRectangle(cornerRadius: 9))
                    }
                    ForEach(model.planGroups) { group in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(group.section.title).font(.system(size: 12, weight: .semibold))
                                Spacer()
                                Text(Fmt.bytes(group.size)).font(.system(size: 12, weight: .semibold))
                            }
                            VStack(spacing: 0) {
                                ForEach(group.items) { item in
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.title).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                                            Muted(verbatim: item.targets.count > 1 ? String(localized: "\(Fmt.count("^[\(item.targets.count) item](inflect: true)")) in \(item.subtitle)")
                      : item.subtitle, size: 11)
                                                .lineLimit(1).truncationMode(.head)
                                        }
                                        Spacer()
                                        Text(Fmt.bytes(item.logicalSize)).font(.system(size: 12)).monospacedDigit()
                                        Button { model.removeFromPlan(item.id) } label: { Image(systemName: Icon.close) }
                                            .buttonStyle(.borderless)
                                            .accessibilityLabel("Remove from plan")
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    Divider().overlay(Palette.line)
                                }
                            }
                            .cardList()
                        }
                    }
                }
                .padding(20)
            }
            .frame(minHeight: 160, maxHeight: 420)
            Divider()
            HStack {
                if model.executing {
                    ProgressView().controlSize(.small)
                    Muted("Checking each item again and moving it to Trash…")
                }
                Spacer()
                Button("Keep Reviewing") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.executing)
                Button(count == model.plan.count ? "Move to Trash" : "Move \(Fmt.count("^[\(count) Item](inflect: true)")) to Trash") { model.runPlan() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(count == 0 || model.executing || model.services.journalProblem != nil)
            }
            .padding(16)
        }
        .frame(width: 560)
        .onChange(of: model.plan.isEmpty) { _, empty in if empty && !model.executing { dismiss() } }
    }
}

struct ResultSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let report = model.lastReport
        let moved = report?.movedItems ?? 0
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Fmt.count("^[\(moved) item](inflect: true)")) moved to Trash").font(.system(size: 17, weight: .semibold))
                Muted("\(Fmt.bytes(report?.movedBytes ?? 0)) is in Trash. Your free space has not changed yet.", size: 13)
            }
            .padding(20)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    stage("Chosen", "Done", done: true)
                    stage("In Trash", moved > 0 ? "Done" : "Nothing moved", done: moved > 0)
                    stage("Empty Trash", "Your call", done: false)
                }
                if let report, !report.notMoved.isEmpty || !report.conflicts.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Not moved").font(.system(size: 12, weight: .semibold))
                        ForEach(report.notMoved) { outcome in
                            Text("\(outcome.title): \(outcome.messages.first ?? "Skipped.")").font(.system(size: 12))
                        }
                        ForEach(report.conflicts, id: \.itemID) { conflict in
                            Text("\(conflict.title): \(conflict.reason)").font(.system(size: 12))
                        }
                    }
                    .foregroundStyle(Palette.warn)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.warnBackground, in: RoundedRectangle(cornerRadius: 9))
                }
                Muted("Changed your mind? Restore anything from History while it is in Trash.")
            }
            .padding(20)
            Divider()
            HStack {
                Button("View History") {
                    dismiss()
                    model.go(.history)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Open Trash in Finder") {
                    Finder.openTrash()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 520)
    }

    func stage(_ title: String, _ detail: String, done: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(detail).font(.system(size: 12))
        }
        .foregroundStyle(done ? Palette.ok : Palette.text)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(done ? Palette.okBackground : Palette.hover, in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            if !done { RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.accent) }
        }
    }
}
