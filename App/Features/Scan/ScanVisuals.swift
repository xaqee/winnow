import SwiftUI

/// Motion pieces for the scan screen. Every continuous effect stops under Reduce Motion.
enum ScanTone {
    static let shimmer = Palette.dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.85, darkAlpha: 0.10)
    static let frameRate = 1.0 / 60

    /// 0...1 position within a repeating cycle of `period` seconds.
    static func cycle(_ date: Date, period: Double) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
    }
}

/// The hero ring: a determinate arc with a radar sweep while scanning, and a check once done.
struct ScanRing: View {
    let fraction: Double
    let finished: Bool
    let stopped: Bool
    var size: CGFloat = 148
    var lineWidth: CGFloat = 10

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let clamped = max(0, min(1, fraction))
        ZStack {
            Circle().strokeBorder(Palette.hover, lineWidth: lineWidth)
            if !finished && !reduceMotion {
                RadarSweep().padding(lineWidth + 5).transition(.opacity)
            }
            Circle()
                .inset(by: lineWidth / 2)
                .trim(from: 0, to: clamped)
                .stroke(Brand.ring, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: Palette.glow.opacity(0.35), radius: 6)
                .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.1), value: clamped)
            if !reduceMotion {
                CompletionRipple(finished: finished)
            }
            center
        }
        .frame(width: size, height: size)
        .background {
            // A background, so the glow can spill past the ring without resizing it.
            Circle()
                .fill(RadialGradient(colors: [Palette.glow.opacity(finished ? 0.10 : 0.18), Palette.glow.opacity(0)],
                                     center: .center, startRadius: size * 0.3, endRadius: size * 0.68))
                .frame(width: size * 1.36, height: size * 1.36)
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.6, bounce: 0.4), value: finished)
        .accessibilityElement()
        .accessibilityLabel("Scan progress")
        .accessibilityValue(finished ? (stopped ? "Stopped" : "Complete") : "\(Int((clamped * 100).rounded())) percent")
    }

    @ViewBuilder
    private var center: some View {
        let percent = Int((max(0, min(1, fraction)) * 100).rounded())
        if finished {
            let fill = stopped ? Palette.text3 : Palette.accent
            Image(systemName: stopped ? "stop.fill" : Icon.check)
                .font(.system(size: size * 0.2, weight: .bold))
                .foregroundStyle(Palette.onAccent)
                .frame(width: size * 0.44, height: size * 0.44)
                .background(fill, in: Circle())
                .shadow(color: fill.opacity(0.35), radius: 10, y: 4)
                .transition(.scale(scale: 0.3).combined(with: .opacity))
        } else {
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(percent)")
                        .font(.system(size: size * 0.24, weight: .bold, design: .rounded))
                        .contentTransition(.numericText(value: Double(percent)))
                    Text("%")
                        .font(.system(size: size * 0.11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.text3)
                }
                .monospacedDigit()
                Text("scanned").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.text3)
            }
            .animation(.snappy, value: percent)
            .transition(.scale(scale: 1.15).combined(with: .opacity))
        }
    }
}

private struct RadarSweep: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: ScanTone.frameRate)) { context in
            Circle()
                .fill(AngularGradient(stops: [.init(color: Palette.glow.opacity(0), location: 0.55),
                                              .init(color: Palette.glow.opacity(0.22), location: 1)],
                                      center: .center, startAngle: .degrees(0), endAngle: .degrees(360)))
                .rotationEffect(.degrees(ScanTone.cycle(context.date, period: 2.4) * 360))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One expanding ring when the scan finishes.
private struct CompletionRipple: View {
    let finished: Bool

    var body: some View {
        Circle()
            .strokeBorder(Palette.accent, lineWidth: 2)
            .keyframeAnimator(initialValue: 0.0, trigger: finished) { content, progress in
                content
                    .scaleEffect(1 + progress * 0.4)
                    .opacity(finished && progress > 0 && progress < 1 ? (1 - progress) * 0.8 : 0)
            } keyframes: { _ in
                CubicKeyframe(1.0, duration: 1.1)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A soft ring that keeps expanding and fading behind an active element.
struct PulseHalo: View {
    var color: Color = Palette.accent
    var period: Double = 1.6
    var maxScale: CGFloat = 1.8

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(minimumInterval: ScanTone.frameRate)) { context in
                let t = ScanTone.cycle(context.date, period: period)
                let eased = 1 - pow(1 - t, 3)
                Circle()
                    .fill(color)
                    .scaleEffect(1 + (maxScale - 1) * eased)
                    .opacity(0.4 * (1 - t))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// A thin track that shows an indeterminate sweep while running, or a fill once measured.
struct ScanTrack: View {
    enum Mode: Equatable { case idle, running, filled(Double), warn }

    let mode: Mode
    var height: CGFloat = 4

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(mode == .warn ? Palette.warnBackground : Palette.hover)
                switch mode {
                case .running:
                    if reduceMotion {
                        Capsule().fill(Palette.accent.opacity(0.4))
                    } else {
                        TimelineView(.animation(minimumInterval: ScanTone.frameRate)) { context in
                            let band = geo.size.width * 0.35
                            Capsule()
                                .fill(LinearGradient(colors: [Palette.accent.opacity(0), Palette.accent, Palette.accent.opacity(0)],
                                                     startPoint: .leading, endPoint: .trailing))
                                .frame(width: band)
                                .offset(x: -band + (geo.size.width + band) * ScanTone.cycle(context.date, period: 1.3))
                        }
                        .transition(.opacity)
                    }
                case let .filled(fraction):
                    Capsule().fill(Brand.sweep(filling: fraction)).frame(width: max(height, geo.size.width * max(0, min(1, fraction))))
                case .idle, .warn:
                    EmptyView()
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
        .animation(.smooth(duration: 0.6), value: mode)
        .accessibilityHidden(true)
    }
}

/// A light band that sweeps across placeholder shapes.
struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if !reduceMotion {
                TimelineView(.animation(minimumInterval: ScanTone.frameRate)) { context in
                    GeometryReader { geo in
                        let band = geo.size.width * 0.6
                        LinearGradient(colors: [.clear, ScanTone.shimmer, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: band)
                            .offset(x: -band + (geo.size.width + band) * ScanTone.cycle(context.date, period: 1.5))
                    }
                }
                .mask { content }
                .allowsHitTesting(false)
            }
        }
    }
}

/// Staggered fade-and-rise when the screen appears.
struct Entrance: ViewModifier {
    let shown: Bool
    let order: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let visible = shown || reduceMotion
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible ? 0 : 16)
            .animation(.spring(duration: 0.6, bounce: 0.2).delay(Double(order) * 0.07), value: shown)
    }
}

extension View {
    func entrance(_ shown: Bool, order: Int) -> some View { modifier(Entrance(shown: shown, order: order)) }
}
