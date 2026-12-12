import Domain
import NativeIntegration
import ScanEngine
import SwiftUI

private enum ScanLayout {
    static let width: CGFloat = 880
}

struct ScanProgressView: View {
    @Environment(AppModel.self) private var model
    @State private var appeared = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScanHero().entrance(appeared, order: 0)
                HStack(alignment: .top, spacing: 14) {
                    StepsCard().entrance(appeared, order: 1)
                    FoundCard().entrance(appeared, order: 2)
                }
                .fixedSize(horizontal: false, vertical: true)
                LocationsCard().entrance(appeared, order: 3)
            }
            .frame(maxWidth: ScanLayout.width)
            .padding(.horizontal, 26)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom, spacing: 0) { ActionBar() }
        .navigationTitle(title)
        .navigationSubtitle("Read-only. Nothing is being changed")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { ThemeToggle() }
        }
        .onAppear { appeared = true }
    }

    var title: String {
        guard model.scan.coreFinished else { return String(localized: "Scanning your Mac") }
        return model.core?.wasStopped == true ? String(localized: "Scan stopped") : String(localized: "Scan complete")
    }
}

/// One core scan step, in the order the engine runs them.
private struct ScanStep {
    let phase: ScanPhase
    let title: String
    let detail: String
    let icon: String

    static func all(includesCaches: Bool) -> [ScanStep] {
        var steps = [ScanStep(phase: .measuring, title: "Measuring folders", detail: "Adding up what each folder holds", icon: Icon.folder)]
        if includesCaches {
            steps.append(ScanStep(phase: .caches, title: "Checking app caches and developer files",
                                  detail: "Checking known cache locations with reviewed rules", icon: Icon.caches))
        }
        steps += [
            ScanStep(phase: .duplicates, title: "Finding identical copies", detail: "Comparing contents to confirm exact copies", icon: Icon.duplicates),
            ScanStep(phase: .largeFiles, title: "Finding large and old files", detail: "Looking for big files you may have forgotten", icon: Icon.large),
        ]
        return steps
    }
}

// MARK: Hero

private struct ScanHero: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let scan = model.scan
        let stopped = model.core?.wasStopped == true
        HStack(spacing: 28) {
            ScanRing(fraction: scan.fraction, finished: scan.coreFinished, stopped: stopped)
            VStack(alignment: .leading, spacing: 12) {
                StatusBadge(stopped: stopped)
                VStack(alignment: .leading, spacing: 4) {
                    ZStack(alignment: .leading) {
                        Text(headline)
                            .font(.system(size: 24, weight: .bold))
                            .tracking(-0.4)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .id(headline)
                            .transition(.blurReplace)
                    }
                    ZStack(alignment: .leading) {
                        Text(detail)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.text2)
                            .fixedSize(horizontal: false, vertical: true)
                            .id(detail)
                            .transition(.opacity)
                    }
                }
                .animation(.smooth(duration: 0.4), value: headline)
                .animation(.smooth(duration: 0.3), value: detail)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
                HStack(spacing: 10) {
                    Metric(label: "Files", value: scan.files.formatted())
                    Metric(label: "Measured", value: Fmt.bytes(scan.bytes))
                    if let finishedAt = scan.finishedAt {
                        Metric(label: "Elapsed", value: Self.elapsed(from: scan.startedAt, to: finishedAt))
                    } else {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Metric(label: "Elapsed", value: Self.elapsed(from: scan.startedAt, to: context.date))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous),
                 tint: LinearGradient(colors: [Palette.tintBackground, Palette.tintBackground.opacity(0)], startPoint: .topLeading, endPoint: .trailing))
    }

    private var currentStep: ScanStep? {
        ScanStep.all(includesCaches: model.scan.includesCaches).first { model.scan.phases[$0.phase] == .running }
    }

    var headline: String {
        let scan = model.scan
        if scan.coreFinished { return model.core?.wasStopped == true ? String(localized: "Scan stopped") : String(localized: "Scan complete") }
        if scan.stopping { return String(localized: "Stopping…") }
        if let step = currentStep { return step.title }
        return scan.phases.values.contains(.done) ? String(localized: "Finishing up…") : String(localized: "Getting ready…")
    }

    var detail: String {
        let scan = model.scan
        if scan.coreFinished {
            if model.core?.wasStopped == true { return String(localized: "Results cover only what was scanned before you stopped.") }
            if model.isContentAnalyzing { return String(localized: "You can look at results now. Understanding contents continues in the background.") }
            return String(localized: "Your results are ready to review.")
        }
        if scan.stopping { return String(localized: "Finishing the current step safely.") }
        guard let step = currentStep else { return String(localized: "Preparing the folders you chose.") }
        if step.phase == .measuring, let root = scan.roots.first(where: { $0.state == .scanning }) {
            return String(localized: "Looking through \(root.location.displayName)")
        }
        return step.detail
    }

    static func elapsed(from start: Date, to end: Date) -> String {
        let seconds = max(0, Int(end.timeIntervalSince(start)))
        return Duration.seconds(seconds).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }
}

private struct StatusBadge: View {
    @Environment(AppModel.self) private var model
    let stopped: Bool

    var body: some View {
        let scan = model.scan
        let steps = ScanStep.all(includesCaches: scan.includesCaches)
        let running = steps.firstIndex { scan.phases[$0.phase] == .running }
        let done = steps.filter { scan.phases[$0.phase] == .done }.count
        HStack(spacing: 6) {
            if scan.coreFinished {
                Image(systemName: stopped ? "stop.circle.fill" : "checkmark.circle.fill")
                    .transition(.scale.combined(with: .opacity))
            } else {
                Circle()
                    .fill(Palette.accent)
                    .frame(width: 7, height: 7)
                    .background { PulseHalo(period: 1.2, maxScale: 2.6) }
                    .padding(.horizontal, 2)
                    .transition(.scale.combined(with: .opacity))
            }
            Text(text(running: running, done: done, total: steps.count))
                .contentTransition(.numericText())
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(stopped ? Palette.warn : Palette.tintText)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(stopped ? Palette.warnBackground : Palette.tintBackground, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.line.opacity(0.5)))
        .animation(.snappy, value: scan.coreFinished)
        .animation(.snappy, value: running)
    }

    func text(running: Int?, done: Int, total: Int) -> String {
        if model.scan.coreFinished { return stopped ? String(localized: "Stopped early") : String(localized: "Complete") }
        if model.scan.stopping { return String(localized: "Stopping") }
        return String(localized: "Scanning · Step \(min(total, (running ?? done) + 1)) of \(total)")
    }
}

private struct Metric: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.text3)
            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minWidth: 104, alignment: .leading)
        .inset()
        .accessibilityElement(children: .combine)
    }
}

private struct CardHeader: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.text3)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: trailing)
            }
        }
    }
}

// MARK: Steps

private struct StepsCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let scan = model.scan
        let steps = ScanStep.all(includesCaches: scan.includesCaches)
        let finished = steps.filter { [.done, .skipped].contains(scan.phases[$0.phase] ?? .waiting) }.count
        VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "Progress", trailing: "\(finished) of \(steps.count)")
                .padding(.bottom, 14)
            ForEach(Array(steps.enumerated()), id: \.element.phase) { index, step in
                StepRow(step: step, state: scan.phases[step.phase] ?? .waiting, isLast: index == steps.count - 1)
            }
            if scan.contentEnabled {
                ContentRow()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
    }
}

private struct StepRow: View {
    let step: ScanStep
    let state: PhaseState
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                StepMarker(icon: step.icon, state: state)
                if !isLast {
                    ZStack(alignment: .top) {
                        Capsule().fill(Palette.line)
                        Capsule().fill(Palette.accent).scaleEffect(x: 1, y: state == .done ? 1 : 0, anchor: .top)
                    }
                    .frame(width: 2)
                    .frame(minHeight: 12, maxHeight: .infinity)
                    .padding(.vertical, 4)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(state == .skipped ? "\(step.title) (stopped)" : step.title)
                    .font(.system(size: 13, weight: state == .running ? .semibold : .regular))
                    .foregroundStyle(state == .waiting || state == .skipped ? Palette.text3 : Palette.text)
                Text(status)
                    .font(.system(size: 11.5, weight: state == .running ? .medium : .regular))
                    .foregroundStyle(state == .running ? Palette.accentText : Palette.text3)
                    .contentTransition(.opacity)
            }
            .padding(.top, 5)
            .padding(.bottom, isLast ? 0 : 12)
            Spacer(minLength: 0)
        }
        // Natural height, so a taller neighbouring card adds space below the steps, not between them.
        .fixedSize(horizontal: false, vertical: true)
        .animation(.smooth(duration: 0.45), value: state)
        .accessibilityElement(children: .combine)
    }

    var status: String {
        switch state {
        case .waiting: String(localized: "Waiting")
        case .running: String(localized: "In progress…")
        case .done: String(localized: "Done")
        case .skipped: String(localized: "Skipped")
        }
    }
}

private struct StepMarker: View {
    let icon: String
    let state: PhaseState

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: state == .done ? .bold : .medium))
            .foregroundStyle(foreground)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 30, height: 30)
            .background(fill, in: Circle())
            .overlay(Circle().strokeBorder(stroke, lineWidth: 1.5))
            .background {
                if state == .running { PulseHalo(maxScale: 1.7) }
            }
            .accessibilityHidden(true)
    }

    var symbol: String {
        switch state {
        case .done: Icon.check
        case .skipped: "minus"
        case .waiting, .running: icon
        }
    }

    var foreground: Color {
        switch state {
        case .waiting, .skipped: Palette.text3
        case .running: Palette.accent
        case .done: Palette.onAccent
        }
    }

    var fill: Color {
        switch state {
        case .waiting: .clear
        case .running: Palette.tintBackground
        case .done: Palette.accent
        case .skipped: Palette.hover
        }
    }

    var stroke: Color {
        switch state {
        case .waiting: Palette.line
        case .running: Palette.accent
        case .done, .skipped: .clear
        }
    }
}

private struct ContentRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let scan = model.scan
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                StepMarker(icon: Icon.spark, state: state)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Understanding contents").font(.system(size: 13))
                        Pill(text: "On this Mac", style: .accent)
                    }
                    Text(contentLabel)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.text3)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: contentLabel)
                }
                Spacer(minLength: 4)
                if scan.contentRunning {
                    Button(scan.contentPaused ? "Resume" : "Pause") { model.toggleContentPause() }
                        .controlSize(.small)
                        .transition(.opacity)
                }
            }
            ProgressBar(fraction: model.content != nil ? 1 : model.contentFraction, height: 5)
                .padding(.leading, 42)
                .accessibilityLabel("Content understanding progress")
            if scan.contentRunning, !scan.contentPaused, let note = model.systemLoad.explanation {
                Muted(verbatim: note, size: 11.5).padding(.leading, 42)
            }
        }
        .padding(.top, 14)
        .overlay(alignment: .top) { Divider().overlay(Palette.line) }
        .padding(.top, 14)
        .animation(.smooth, value: scan.contentRunning)
        .animation(.smooth(duration: 0.45), value: state)
    }

    /// Shown with the same marker as the scan steps.
    var state: PhaseState {
        let scan = model.scan
        if model.content != nil { return .done }
        return scan.contentRunning && !scan.contentPaused ? .running : .waiting
    }

    var contentLabel: String {
        let scan = model.scan
        if model.content != nil { return String(localized: "Done") }
        if !scan.coreFinished && !scan.contentRunning { return String(localized: "Starts after the scan") }
        if scan.contentPaused { return String(localized: "Paused") }
        return String(localized: "\(scan.contentDone.formatted()) of \(scan.contentTotal.formatted()) files")
    }
}

// MARK: Found so far

private struct Finding: Identifiable {
    enum Tone { case normal, none, warn }

    let id: String
    let icon: String
    let value: String
    let caption: String
    var tone: Tone = .normal

    static func from(_ discovery: ScanDiscovery) -> [Finding] {
        switch discovery {
        case let .measured(bytes, locations):
            [Finding(id: "measured", icon: Icon.disk, value: Fmt.bytes(bytes), caption: "across \(Fmt.count("^[\(locations) location](inflect: true)"))")]
        case let .unreadable(count):
            [Finding(id: "unreadable", icon: "eye.slash", value: Fmt.count("^[\(count) item](inflect: true)"), caption: "could not be read and will not be touched", tone: .warn)]
        case let .caches(bytes, developer):
            [bytes > 0 ? Finding(id: "caches", icon: Icon.caches, value: Fmt.bytes(bytes), caption: "of app caches") : nil,
             developer > 0 ? Finding(id: "developer", icon: Icon.developer, value: Fmt.bytes(developer), caption: "of developer files") : nil]
                .compactMap { $0 }
        case let .duplicates(groups, bytes):
            [groups > 0
                ? Finding(id: "duplicates", icon: Icon.duplicates, value: Fmt.bytes(bytes), caption: "of identical copies in \(Fmt.count("^[\(groups) group](inflect: true)"))")
                : Finding(id: "duplicates", icon: Icon.duplicates, value: "None", caption: "identical copies found", tone: .none)]
        case let .largeFiles(count, bytes):
            [count > 0
                ? Finding(id: "large", icon: Icon.large, value: Fmt.bytes(bytes), caption: "in \(Fmt.count("^[\(count) large or old file](inflect: true)"))")
                : Finding(id: "large", icon: Icon.large, value: "None", caption: "very large files found", tone: .none)]
        case let .similar(pairs):
            [pairs > 0
                ? Finding(id: "similar", icon: Icon.similar, value: pairs.formatted(), caption: pairs == 1 ? "similar pair to compare" : "similar pairs to compare")
                : Finding(id: "similar", icon: Icon.similar, value: "None", caption: "similar files found", tone: .none)]
        case let .categorized(files):
            [Finding(id: "categorized", icon: Icon.categories, value: files.formatted(), caption: files == 1 ? "file sorted into categories" : "files sorted into categories")]
        }
    }
}

private struct FoundCard: View {
    @Environment(AppModel.self) private var model

    private let columns = [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), spacing: 10, alignment: .top)]

    var body: some View {
        let findings = model.scan.discoveries.flatMap(Finding.from)
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Found so far", trailing: findings.isEmpty ? nil : Fmt.count("^[\(findings.filter { $0.tone != .none }.count) finding](inflect: true)"))
            if findings.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    if !model.scan.coreFinished {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(0..<4, id: \.self) { _ in SkeletonTile() }
                        }
                    }
                    Muted(model.scan.coreFinished ? "Nothing was found before the scan ended." : "Results appear here as the scan finds them.")
                }
                .transition(.opacity)
            } else {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(findings) { finding in
                        FindingTile(finding: finding)
                            .transition(.asymmetric(insertion: .scale(scale: 0.85).combined(with: .opacity), removal: .opacity))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .animation(.spring(duration: 0.5, bounce: 0.3), value: findings.map(\.id))
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
    }
}

private struct FindingTile: View {
    let finding: Finding

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: finding.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(iconForeground)
                .frame(width: 28, height: 28)
                .background(iconBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(finding.value)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(finding.tone == .none ? Palette.text3 : Palette.text)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: finding.value)
                Text(finding.caption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.text3)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .inset()
        .accessibilityElement(children: .combine)
    }

    var iconForeground: Color {
        switch finding.tone {
        case .normal: Palette.tintText
        case .none: Palette.text3
        case .warn: Palette.warn
        }
    }

    var iconBackground: Color {
        switch finding.tone {
        case .normal: Palette.tintBackground
        case .none: Palette.hover
        case .warn: Palette.warnBackground
        }
    }
}

private struct SkeletonTile: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.hover).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(Palette.hover).frame(width: 64, height: 12)
                Capsule().fill(Palette.hover).frame(width: 96, height: 8)
            }
            .padding(.top, 3)
        }
        .modifier(Shimmer())
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inset()
        .accessibilityHidden(true)
    }
}

// MARK: Locations

private struct LocationsCard: View {
    @Environment(AppModel.self) private var model

    private let columns = [GridItem(.flexible(), spacing: 28, alignment: .top), GridItem(.flexible(), spacing: 28, alignment: .top)]

    var body: some View {
        let roots = model.scan.roots
        let settled = roots.filter { $0.state != .waiting && $0.state != .scanning }.count
        let largest = roots.map(\.allocatedBytes).max() ?? 0
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Locations", trailing: roots.isEmpty ? nil : "\(settled) of \(roots.count)")
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ForEach(roots) { root in
                    LocationRow(root: root, largest: largest)
                }
                ProtectedRow()
            }
            if roots.contains(where: { $0.state == .denied }) {
                HStack(spacing: 10) {
                    Image(systemName: "hand.raised").accessibilityHidden(true)
                    Text("Some folders need your permission. macOS asks the first time; you can change it in Privacy & Security.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Open Privacy Settings") { Finder.openPrivacySettings() }.controlSize(.small)
                }
                .font(.system(size: 12))
                .foregroundStyle(Palette.warn)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Palette.warnBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.smooth, value: roots.contains(where: { $0.state == .denied }))
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

private struct LocationRow: View {
    let root: RootCoverage
    let largest: Int64

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(problem ? Palette.warn : root.state == .waiting ? Palette.text3 : Palette.tintText)
                .symbolEffect(.pulse, isActive: root.state == .scanning)
                .frame(width: 28, height: 28)
                .background(problem ? Palette.warnBackground : root.state == .waiting ? Palette.hover : Palette.tintBackground,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(root.location.displayName)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(root.state == .waiting ? Palette.text2 : Palette.text)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    status
                }
                ScanTrack(mode: track)
            }
        }
        .animation(.smooth(duration: 0.4), value: root.state)
        .accessibilityElement(children: .combine)
    }

    var problem: Bool { [.denied, .missing, .partial, .notScanned].contains(root.state) }

    var icon: String {
        if root.isCloudSynced { return "icloud" }
        if root.location.path.hasPrefix("/Volumes/") { return "externaldrive" }
        return Icon.folder
    }

    var track: ScanTrack.Mode {
        switch root.state {
        case .waiting: .idle
        case .scanning: .running
        case .denied, .missing, .notScanned: .warn
        case .done, .partial, .stopped:
            root.allocatedBytes > 0 && largest > 0 ? .filled(Double(root.allocatedBytes) / Double(largest)) : .idle
        }
    }

    @ViewBuilder
    var status: some View {
        switch root.state {
        case .waiting: Muted("Waiting", size: 11.5)
        case .scanning:
            Text("Scanning…").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.accentText)
        case .done:
            Text(Fmt.bytes(root.allocatedBytes) + (root.isCloudSynced ? " · in iCloud" : ""))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Palette.text2)
                .monospacedDigit()
        case .partial: Pill(text: "\(Fmt.bytes(root.allocatedBytes)) · \(root.unreadable) unreadable", style: .warn)
        case .denied: Pill(text: "Not allowed", style: .warn)
        case .missing: Pill(text: "Not found", style: .warn)
        case .notScanned: Pill(text: "Not scanned", style: .warn)
        case .stopped: Pill(text: root.allocatedBytes > 0 ? "Stopped · \(Fmt.bytes(root.allocatedBytes))" : "Stopped")
        }
    }
}

private struct ProtectedRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: Icon.lock)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.text3)
                .frame(width: 28, height: 28)
                .background(Palette.hover, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("Mail and Messages").font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 4)
                    Pill(text: "Protected, not scanned")
                }
                ScanTrack(mode: .idle)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Actions

private struct ActionBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let scan = model.scan
        HStack(spacing: 12) {
            Image(systemName: scan.coreFinished ? Icon.shield : Icon.lock)
                .foregroundStyle(Palette.accent)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(Palette.text2)
                .contentTransition(.opacity)
            Spacer(minLength: 12)
            if !scan.coreFinished {
                Button(scan.stopping ? "Stopping…" : "Stop Scan") { model.stopScan() }
                    .controlSize(.large)
                    .disabled(scan.stopping)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            } else {
                Button {
                    model.seeResults()
                } label: {
                    HStack(spacing: 6) {
                        Text("See Results")
                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold))
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
        // A floating glass capsule; the inset keeps the button's capsule concentric with it.
        .padding(.leading, 20)
        .padding(.trailing, 7)
        .padding(.vertical, 7)
        .glassEffect(.regular, in: Capsule())
        .frame(maxWidth: ScanLayout.width)
        .padding(.horizontal, 26)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .animation(.spring(duration: 0.45, bounce: 0.3), value: scan.coreFinished)
    }

    var message: String {
        let scan = model.scan
        if scan.coreFinished { return String(localized: "Nothing on your Mac was changed. You choose what to clean up next.") }
        if scan.stopping { return String(localized: "Stopping keeps everything found so far.") }
        return String(localized: "Read-only. You can stop at any time and review what was found so far.")
    }
}
