import SwiftUI

/// Time-based choreography for the launch and About animations. Every frame is a pure
/// function of elapsed seconds, so a sequence can be skipped, paused or snapshotted.
enum Motion {
    /// Progress of `t` through the window that starts at `start`, clamped to 0...1.
    static func progress(_ t: Double, _ start: Double, _ duration: Double) -> Double {
        guard duration > 0 else { return t >= start ? 1 : 0 }
        return min(1, max(0, (t - start) / duration))
    }

    static func easeOut(_ x: Double) -> Double { 1 - pow(1 - x, 3) }

    static func easeInOut(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }

    /// Ease-out with a small overshoot, for things that spring into place.
    static func easeOutBack(_ x: Double) -> Double {
        let c1 = 1.70158, c3 = c1 + 1
        return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
    }

    /// Deterministic value in 0..<1 for a seed, stable across frames.
    static func noise(_ seed: Int) -> Double {
        let x = sin(Double(seed) * 12.9898 + 78.233) * 43758.5453
        return x - floor(x)
    }
}

/// The brand's storage ring: category arcs filling a disk clockwise from the top, with the
/// remainder of the turn left as free space.
enum StorageRing {
    static let shares: [Double] = [0.19, 0.14, 0.11, 0.09, 0.07, 0.06, 0.04]
    static let gap = 0.022
    static let starts: [Double] = shares.indices.map { index in shares[..<index].reduce(0, +) + Double(index) * gap }

    /// Angle in radians of a turn fraction, measured clockwise from the top.
    static func angle(_ fraction: Double) -> Double { fraction * 2 * .pi - .pi / 2 }
}

/// Draws the storage ring's arcs. `fill` grows an arc along the ring; `clear` thins it,
/// pushes it outward and fades it.
struct StorageArcs: View {
    let diameter: CGFloat
    let lineWidth: CGFloat
    let fill: (Int) -> Double
    var clear: (Int) -> Double = { _ in 0 }

    var body: some View {
        // Round caps extend past the trim ends; inset them so the gaps stay visible.
        let inset = Double(lineWidth / 2) / (Double.pi * Double(diameter))
        ZStack {
            ForEach(StorageRing.shares.indices, id: \.self) { index in
                let grown = fill(index)
                let cleared = clear(index)
                let start = StorageRing.starts[index] + inset
                let length = max(0, StorageRing.shares[index] - inset * 2)
                Circle()
                    .trim(from: start, to: start + length * grown)
                    .stroke(Palette.seriesColor(index), style: StrokeStyle(lineWidth: lineWidth * (1 - 0.6 * cleared), lineCap: .round))
                    .frame(width: diameter, height: diameter)
                    .rotationEffect(.degrees(-90))
                    .scaleEffect(1 + 0.12 * cleared)
                    .opacity(grown > 0.001 ? 1 - cleared : 0)
            }
        }
        .frame(width: diameter + lineWidth, height: diameter + lineWidth)
    }
}

/// A light band that sweeps across the brand mark while `phase` runs from 0 to 1.
struct ShimmerBand: View {
    let phase: Double
    let size: CGFloat

    var body: some View {
        if phase > 0 && phase < 1 {
            LinearGradient(colors: [.white.opacity(0), .white.opacity(0.6), .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                .frame(width: size * 0.45, height: size * 2)
                .rotationEffect(.degrees(22))
                .offset(x: (phase * 2 - 1) * size * 1.1)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Draws text glyph by glyph, each fading, rising and sharpening in turn. Keeps the
/// font's kerning and each run's color.
struct CascadeTextRenderer: TextRenderer {
    var t: Double
    var start: Double
    var stagger = 0.035
    var duration = 0.45

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var index = 0
        for line in layout {
            for run in line {
                for glyph in run {
                    let p = Motion.easeOut(Motion.progress(t, start + Double(index) * stagger, duration))
                    index += 1
                    guard p > 0 else { continue }
                    var copy = context
                    copy.opacity = p
                    copy.translateBy(x: 0, y: 12 * (1 - p))
                    if p < 1 { copy.addFilter(.blur(radius: 6 * (1 - p))) }
                    copy.draw(glyph)
                }
            }
        }
    }
}
