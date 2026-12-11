import SwiftUI

/// Launch intro: a disk ring fills with categories, the clutter clears into particles and a
/// clean ring sweeps in behind it. Click or press any key to skip. With Reduce Motion it
/// shows the finished frame briefly instead.
struct SplashView: View {
    var onFinish: () -> Void

    static let duration = 2.4

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var finished = false
    @FocusState private var focused: Bool

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            SplashFrame(t: reduceMotion ? Self.duration : context.date.timeIntervalSince(start))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { WindowBackdrop() }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(phases: .down) { _ in
            finish()
            return .handled
        }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .task {
            focused = true
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.9 : Self.duration))
            finish()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mac Cleaner")
        .accessibilityHint("Starting. Press any key to skip.")
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinish()
    }
}

extension AnyTransition {
    /// The splash zooms gently toward the viewer as it dissolves.
    static var splashExit: AnyTransition {
        .modifier(active: SplashExit(active: true), identity: SplashExit(active: false))
    }
}

private struct SplashExit: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(active ? 1.06 : 1)
            .blur(radius: active ? 14 : 0)
            .opacity(active ? 0 : 1)
    }
}

private struct SplashFrame: View {
    let t: Double

    static let ring: CGFloat = 176
    static let stroke: CGFloat = 10

    var body: some View {
        let bloom = Motion.easeOut(Motion.progress(t, 0, 0.9))
        ZStack {
            RadialGradient(colors: [Palette.accent.opacity(0.2), Palette.accent.opacity(0)], center: .center, startRadius: 0, endRadius: 380)
                .scaleEffect(0.6 + 0.4 * bloom)
                .opacity(bloom)
                .offset(y: -60)
            VStack(spacing: 30) {
                emblem
                VStack(spacing: 12) {
                    Text("Mac \(Text("Cleaner").foregroundStyle(Palette.accent))")
                        .font(.system(size: 38, weight: .bold))
                        .tracking(-0.8)
                        .foregroundStyle(Palette.text)
                        .textRenderer(CascadeTextRenderer(t: t, start: 0.55))
                    Text("See what fills your Mac. Choose what goes.")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.text2)
                        .opacity(Motion.easeOut(Motion.progress(t, 1.0, 0.45)))
                        .offset(y: 6 * (1 - Motion.easeOut(Motion.progress(t, 1.0, 0.45))))
                }
                promises
            }
            .offset(y: -12)
        }
    }

    // MARK: Emblem

    var emblem: some View {
        let radius = Double(Self.ring) / 2
        let settle = Motion.easeOut(Motion.progress(t, 0.15, 0.95))
        return ZStack {
            // The disk's track recedes once the clean ring takes over.
            Circle()
                .stroke(Palette.line, lineWidth: Self.stroke)
                .frame(width: Self.ring, height: Self.ring)
                .opacity(Motion.easeOut(Motion.progress(t, 0.05, 0.4)) * (1 - 0.6 * Motion.easeInOut(Motion.progress(t, 1.05, 0.7))))
            StorageArcs(diameter: Self.ring, lineWidth: Self.stroke,
                        fill: { Motion.easeOut(Motion.progress(t, 0.18 + 0.06 * Double($0), 0.36)) },
                        clear: { Motion.easeInOut(Motion.progress(t, 0.95 + 0.05 * Double($0), 0.32)) })
                .rotationEffect(.degrees(-40 * (1 - settle)))
            particles(radius: radius)
            cleanRing(radius: radius)
            pulse
            mark
        }
        // Particles and the pulse may spill past this frame; it only sets the spacing.
        .frame(width: Self.ring + 40, height: Self.ring + 40)
    }

    /// Each category arc bursts into a few dots as it clears.
    func particles(radius: Double) -> some View {
        ZStack {
            ForEach(StorageRing.shares.indices, id: \.self) { segment in
                ForEach(0..<7, id: \.self) { index in
                    let seed = segment * 7 + index
                    let fraction = StorageRing.starts[segment] + StorageRing.shares[segment] * (Double(index) + 0.5) / 7
                    let begin = 0.95 + 0.05 * Double(segment) + 0.1 * Motion.noise(seed)
                    let q = Motion.easeOut(Motion.progress(t, begin, 0.6 + 0.25 * Motion.noise(seed + 101)))
                    let distance = radius + (12 + 44 * Motion.noise(seed + 211)) * q
                    let angle = StorageRing.angle(fraction) + (Motion.noise(seed + 307) - 0.5) * 0.25 * q
                    let size = 2 + 3.5 * Motion.noise(seed + 401)
                    Circle()
                        .fill(Palette.seriesColor(segment))
                        .frame(width: size, height: size)
                        .offset(x: cos(angle) * distance, y: sin(angle) * distance)
                        .opacity(q > 0 && q < 1 ? 1 - q : 0)
                }
            }
        }
    }

    /// The tidy ring that sweeps in as the categories clear, led by a bright head.
    func cleanRing(radius: Double) -> some View {
        let sweep = Motion.easeInOut(Motion.progress(t, 1.05, 0.7))
        let head = StorageRing.angle(sweep)
        // Starts and ends on the same color so the finished ring has no seam.
        let gradient = AngularGradient(colors: [0x17A08E, 0x3FCDB8, 0x17A08E, 0x0B6E62, 0x17A08E].map { Palette.hex($0) }, center: .center)
        return ZStack {
            Circle()
                .trim(from: 0, to: sweep)
                .stroke(gradient, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .frame(width: Self.ring, height: Self.ring)
                .rotationEffect(.degrees(-90))
                .shadow(color: Palette.accent.opacity(0.45), radius: 8)
                .opacity(sweep > 0.001 ? 1 : 0)
            Circle()
                .fill(.white)
                .frame(width: 9, height: 9)
                .shadow(color: Palette.hex(0x3FCDB8), radius: 6)
                .offset(x: cos(head) * radius, y: sin(head) * radius)
                .opacity(sin(.pi * sweep))
        }
    }

    /// A soft ring that breathes outward once the disk is clear.
    var pulse: some View {
        let u = Motion.easeOut(Motion.progress(t, 1.72, 0.65))
        return Circle()
            .stroke(Palette.accent.opacity(0.4 * (1 - u)), lineWidth: 2)
            .frame(width: Self.ring, height: Self.ring)
            .scaleEffect(1 + 0.32 * u)
            .opacity(u > 0 && u < 1 ? 1 : 0)
    }

    var mark: some View {
        let pop = Motion.progress(t, 0.15, 0.6)
        return BrandMark(size: 70)
            .overlay(ShimmerBand(phase: Motion.progress(t, 1.6, 0.55), size: 70))
            .shadow(color: BrandMark.shadow.opacity(0.35), radius: 14, y: 6)
            .scaleEffect(0.35 + 0.65 * Motion.easeOutBack(pop))
            .opacity(Motion.easeOut(Motion.progress(t, 0.15, 0.3)))
    }

    // MARK: Promises

    static let promiseItems: [(icon: String, title: String)] = [
        (Icon.lock, "Private by design"),
        (Icon.shield, "You stay in charge"),
        (Icon.restore, "Easy to undo"),
    ]

    var promises: some View {
        HStack(spacing: 8) {
            ForEach(Array(Self.promiseItems.enumerated()), id: \.offset) { index, item in
                let p = Motion.easeOut(Motion.progress(t, 1.2 + 0.08 * Double(index), 0.4))
                HStack(spacing: 6) {
                    Image(systemName: item.icon).foregroundStyle(Palette.accent)
                    Text(item.title).foregroundStyle(Palette.text2)
                }
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .surface(Capsule())
                .opacity(p)
                .offset(y: 8 * (1 - p))
            }
        }
    }
}
