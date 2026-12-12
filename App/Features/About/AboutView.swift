import SwiftUI

/// Bundle and system facts shown in About.
enum AppInfo {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—" }
    /// The Info.plist notice carries no year, so it never goes stale; the current Gregorian year is added after "©".
    static var copyright: String? {
        guard let notice = Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String else { return nil }
        let year = Calendar(identifier: .gregorian).component(.year, from: .now)
        return notice.replacingOccurrences(of: "© ", with: "© \(year) ")
    }
    /// Website, also the support and contact page. Links open in the browser; the app itself makes no network requests.
    static let supportURL = URL(string: "https://xaqee.com/winnow")!
    static let sourceURL = URL(string: "https://github.com/xaqee/winnow")!
    /// Shown on the privacy policy. Change it whenever the policy text changes.
    static let privacyPolicyDate = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 11).date!

    static var system: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let patch = version.patchVersion > 0 ? ".\(version.patchVersion)" : ""
        return String(localized: "macOS \(version.majorVersion).\(version.minorVersion)\(patch)")
    }

    static var architecture: String {
        #if arch(arm64)
        String(localized: "Apple silicon")
        #else
        String(localized: "Intel")
        #endif
    }
}

/// The About window: an animated emblem, the version, and three short pages.
struct AboutView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var shown = false
    @Namespace private var tabs

    var body: some View {
        VStack(spacing: 0) {
            AboutEmblem()
            identity
            tabBar
                .padding(.top, 20)
                .entrance(shown, order: 4)
            ZStack(alignment: .top) {
                page
                    .id(model.aboutPage)
                    .transition(.blurReplace)
            }
            .frame(height: 240, alignment: .top)
            .padding(.top, 18)
            .padding(.horizontal, 28)
            VStack(spacing: 4) {
                Text("Winnow is an open-source project by Xaqee.").foregroundStyle(Palette.text2)
                if let copyright = AppInfo.copyright {
                    Text(copyright).foregroundStyle(Palette.text3)
                }
                HStack(spacing: 6) {
                    Button("Privacy Policy") { openWindow(id: "privacy") }
                    Text("·").foregroundStyle(Palette.text3).accessibilityHidden(true)
                    Link("Support", destination: AppInfo.supportURL)
                    Text("·").foregroundStyle(Palette.text3).accessibilityHidden(true)
                    Link("Source Code", destination: AppInfo.sourceURL)
                }
                .buttonStyle(.link)
                .foregroundStyle(Palette.accentText)
            }
            .font(.system(size: 11))
            .padding(.top, 10)
            .entrance(shown, order: 6)
        }
        .padding(.bottom, 20)
        .frame(width: 540)
        .background { background }
        .animation(.smooth(duration: 0.38), value: model.aboutPage)
        .tint(Palette.accent)
        .onAppear { shown = true }
    }

    var identity: some View {
        VStack(spacing: 6) {
            VStack(spacing: 2) {
                Text("Winnow")
                    .font(.system(size: 28, weight: .bold))
                    .tracking(-0.5)
                    .foregroundStyle(Palette.text)
                Text("Disk Space Cleanup")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.text2)
            }
            .accessibilityElement(children: .combine)
            .entrance(shown, order: 1)
            HStack(spacing: 6) {
                Text("Version \(AppInfo.version) (\(AppInfo.build))").textSelection(.enabled)
                Text("·").accessibilityHidden(true)
                Text(AppInfo.architecture)
            }
            .font(.system(size: 12))
            .foregroundStyle(Palette.text3)
            .monospacedDigit()
            .entrance(shown, order: 2)
            Text("Free up space. Keep what matters.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.text2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
                .padding(.top, 4)
                .entrance(shown, order: 3)
        }
    }

    /// A Liquid Glass capsule control; the tinted selection slides between pages.
    var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(AboutPage.allCases) { page in
                let selected = model.aboutPage == page
                Button {
                    model.aboutPage = page
                } label: {
                    Label(page.title, systemImage: page.icon)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(selected ? Palette.tintText : Palette.text2)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(Palette.selection)
                                    .matchedGeometryEffect(id: "selection", in: tabs)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .glassEffect(.regular, in: Capsule())
    }

    @ViewBuilder
    var page: some View {
        switch model.aboutPage {
        case .overview: OverviewPage()
        case .safety: SafetyPage()
        case .credits: CreditsPage()
        }
    }

    var background: some View {
        WindowBackdrop().ignoresSafeArea()
    }
}

// MARK: Emblem

/// The brand mark inside slowly turning storage rings. Pauses while the app is inactive and
/// holds still with Reduce Motion.
private struct AboutEmblem: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState
    @State private var clock = PausableClock()

    var body: some View {
        let paused = reduceMotion || activeState == .inactive
        TimelineView(.animation(paused: paused)) { context in
            // 4 s is past the entrance and between shimmer passes.
            EmblemFrame(t: reduceMotion ? 4 : clock.elapsed(at: context.date))
        }
        .frame(width: 196, height: 196)
        .onChange(of: paused, initial: true) { _, isPaused in clock.set(paused: isPaused) }
        .accessibilityHidden(true)
    }
}

/// Elapsed time that stops while paused, so motion resumes where it left off. Pausing skips
/// past the entrance, so a window that opens or goes inactive mid-entrance still shows the
/// finished emblem rather than freezing it half-drawn.
private struct PausableClock {
    /// Past the entrance and the first shimmer pass.
    static let settled = 2.4

    private var banked: Double = 0
    private var runningSince: Date? = Date()

    func elapsed(at date: Date) -> Double {
        banked + (runningSince.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    mutating func set(paused: Bool) {
        if paused, let since = runningSince {
            banked = max(Self.settled, banked + Date().timeIntervalSince(since))
            runningSince = nil
        } else if !paused, runningSince == nil {
            runningSince = Date()
        }
    }
}

private struct EmblemFrame: View {
    let t: Double

    var body: some View {
        let enter = Motion.easeOut(Motion.progress(t, 0, 0.9))
        let breathe = 1 + 0.04 * sin(t * 2 * .pi / 5)
        ZStack {
            RadialGradient(colors: [Palette.glow.opacity(0.26), Palette.glow.opacity(0)], center: .center, startRadius: 4, endRadius: 98)
                .scaleEffect(breathe * (0.7 + 0.3 * enter))
                .opacity(enter)
            Circle()
                .stroke(Palette.text3.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [1.5, 5]))
                .frame(width: 172, height: 172)
                .rotationEffect(.degrees(t * 5))
                .scaleEffect(0.85 + 0.15 * enter)
                .opacity(enter)
            StorageArcs(diameter: 136, lineWidth: 7,
                        fill: { Motion.easeOut(Motion.progress(t, 0.15 + 0.06 * Double($0), 0.5)) })
                .rotationEffect(.degrees(-t * 4 - 40 * (1 - enter)))
            Circle()
                .stroke(AngularGradient(colors: [Palette.accent.opacity(0), Palette.accent], center: .center),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .frame(width: 104, height: 104)
                .rotationEffect(.degrees(t * 40))
                .opacity(Motion.easeOut(Motion.progress(t, 0.5, 0.6)))
            satellite(radius: 86, speed: 14, phase: 200, size: 5, color: Palette.accent)
            satellite(radius: 60, speed: -24, phase: 40, size: 4, color: Palette.seriesColor(2))
            BrandMark(size: 58)
                .overlay(ShimmerBand(phase: shimmer, size: 58))
                .shadow(color: BrandMark.shadow.opacity(0.35), radius: 10, y: 4)
                .scaleEffect(0.4 + 0.6 * Motion.easeOutBack(Motion.progress(t, 0.1, 0.65)))
                .opacity(Motion.easeOut(Motion.progress(t, 0.1, 0.3)))
                .offset(y: 2.5 * sin(t * 2 * .pi / 4.5))
        }
        .frame(width: 196, height: 196)
    }

    /// One pass every six seconds, starting after the entrance.
    var shimmer: Double {
        guard t > 1.2 else { return 0 }
        return (t - 1.2).truncatingRemainder(dividingBy: 6) / 0.9
    }

    func satellite(radius: Double, speed: Double, phase: Double, size: CGFloat, color: Color) -> some View {
        let angle = (phase + t * speed) * .pi / 180
        return Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: color.opacity(0.6), radius: 3)
            .offset(x: cos(angle) * radius, y: sin(angle) * radius)
            .opacity(Motion.easeOut(Motion.progress(t, 0.6, 0.6)))
    }
}

// MARK: Pages

private struct OverviewPage: View {
    @State private var shown = false

    static let screens: [Screen] = [.explorer, .duplicates, .similar, .categories, .caches, .largeFiles]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Array(Self.screens.enumerated()), id: \.element) { index, screen in
                HStack(spacing: 10) {
                    IconBadge(symbol: screen.icon, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(screen.title).font(.system(size: 12.5, weight: .semibold))
                        Muted(verbatim: screen.subtitle, size: 11).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .card()
                .accessibilityElement(children: .combine)
                .entrance(shown, order: index)
            }
        }
        .onAppear { shown = true }
    }
}

private struct SafetyPage: View {
    @State private var shown = false

    static let principles: [(icon: String, title: String, detail: String)] = [
        (Icon.eye, "Read-only until you approve", "Scanning only reads. Nothing changes without your approval."),
        (Icon.trash, "Trash, never erase", "Files go to Trash, so you can put them back."),
        (Icon.history, "Restore from History", "Each cleanup is recorded, so you can restore anything still in Trash."),
        (Icon.lock, "Private by design", "Scans and AI run on this Mac. Nothing is uploaded."),
        (Icon.spark, "Suggestions, not verdicts", "Categories and similarity scores guide review. You decide what goes."),
        ("nosign", "Exclusions respected", "Excluded folders are never scanned and never cleaned."),
    ]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 18, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 16) {
            ForEach(Array(Self.principles.enumerated()), id: \.offset) { index, principle in
                HStack(alignment: .top, spacing: 10) {
                    IconBadge(symbol: principle.icon, size: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(principle.title).font(.system(size: 12.5, weight: .semibold))
                        Muted(verbatim: principle.detail, size: 11).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .entrance(shown, order: index)
            }
        }
        .padding(.top, 4)
        .onAppear { shown = true }
    }
}

private struct CreditsPage: View {
    @Environment(AppModel.self) private var model
    @State private var shown = false
    @State private var showLicense = false

    static let frameworks = ["SwiftUI", "AppKit", "Vision", "Natural Language", "PDFKit", "AVFoundation", "Image I/O", "CryptoKit",
                             "Quick Look"]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Open source").entrance(shown, order: 0)
            HStack(spacing: 10) {
                IconBadge(symbol: "cylinder.split.1x2", size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("GRDB.swift").font(.system(size: 12.5, weight: .semibold))
                    Muted("SQLite toolkit that keeps history and corrections on this Mac", size: 11)
                    Muted("MIT License · © 2015–2025 Gwendal Roué", size: 11)
                }
                Spacer(minLength: 8)
                Button("License") { showLicense.toggle() }
                    .controlSize(.small)
                    .popover(isPresented: $showLicense, arrowEdge: .trailing) { LicenseText() }
            }
            .padding(10)
            .card()
            .entrance(shown, order: 1)

            SectionLabel(text: "Apple frameworks").padding(.top, 6).entrance(shown, order: 2)
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(Self.frameworks, id: \.self) { Pill(verbatim: $0) }
            }
            .entrance(shown, order: 3)

            SectionLabel(text: "This Mac").padding(.top, 6).entrance(shown, order: 4)
            HStack(spacing: 6) {
                Muted("\(AppInfo.system) · \(AppInfo.architecture)")
                if let directory = model.services.storage?.directory {
                    Muted("·").accessibilityHidden(true)
                    Muted("Data in \(Fmt.path(directory.path))")
                        .lineLimit(1)
                        .truncationMode(.middle)
                    RevealButton(path: directory.path)
                }
                Spacer(minLength: 0)
            }
            .entrance(shown, order: 5)
        }
        .onAppear { shown = true }
    }
}

private struct LicenseText: View {
    var body: some View {
        ScrollView {
            Text(Credits.grdbLicense)
                .font(.system(size: 11))
                .foregroundStyle(Palette.text2)
                .textSelection(.enabled)
                .padding(14)
        }
        .frame(width: 380, height: 260)
    }
}

enum Credits {
    /// Verbatim from GRDB.swift's LICENSE.
    static let grdbLicense = """
    Copyright (C) 2015-2025 Gwendal Roué

    Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
    """
}

/// Opens the custom About window from the app menu.
struct AboutMenuItem: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("About Winnow") { openWindow(id: "about") }
    }
}

/// Help menu: the About overview (which explains every screen, next to the safety rules), the
/// privacy policy and the support page.
struct HelpMenuItems: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Winnow Help") {
            model.aboutPage = .overview
            openWindow(id: "about")
        }
        .keyboardShortcut("?", modifiers: .command)
        Button("Privacy Policy") { openWindow(id: "privacy") }
        Divider()
        Link("Contact Support", destination: AppInfo.supportURL)
    }
}
