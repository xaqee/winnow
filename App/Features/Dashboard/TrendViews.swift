import Charts
import Domain
import SwiftUI

/// Free space over time, from readings taken while ClearSpace is open. One series, so no legend:
/// the title names it. The low-space warning level is a labeled reference line when alerts are on.
struct StorageTrendSection: View {
    @Environment(AppModel.self) private var model
    @State private var hovered: VolumeReading?

    var body: some View {
        let points = model.trendReadings
        if points.count >= 2, let first = points.first, let last = points.last, last.date.timeIntervalSince(first.date) >= 3_600 {
            VStack(alignment: .leading, spacing: 10) {
                AdaptiveStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Free space on \(model.volume.name)").font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                    Picker("Range", selection: Binding(get: { model.trendDays }, set: { model.trendDays = $0 })) {
                        Text("30 days").tag(30)
                        Text("90 days").tag(90)
                        Text("1 year").tag(365)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                chart(points)
                    .frame(height: 160)
                    .padding(14)
                    .card()
                Muted(verbatim: caption(first: first, last: last), size: 11)
            }
        }
    }

    func chart(_ points: [VolumeReading]) -> some View {
        Chart {
            ForEach(points) { reading in
                LineMark(x: .value("Date", reading.date), y: .value("Free", Double(reading.available) / 1e9))
                    .foregroundStyle(Palette.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            if model.lowSpaceAlerts {
                RuleMark(y: .value("Warning level", Double(model.lowSpaceThreshold) / 1e9))
                    .foregroundStyle(Palette.text3)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Warn below \(Fmt.bytes(model.lowSpaceThreshold))").font(.system(size: 10)).foregroundStyle(Palette.text3)
                    }
            }
            if let hovered {
                RuleMark(x: .value("Date", hovered.date)).foregroundStyle(Palette.text3.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Date", hovered.date), y: .value("Free", Double(hovered.available) / 1e9))
                    .foregroundStyle(Palette.accent)
                    .symbolSize(64)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Fmt.bytes(hovered.available) + " free").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.text)
                            Text(hovered.date.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 10)).foregroundStyle(Palette.text2)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
            }
        }
        .chartYAxisLabel("GB free")
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisGridLine().foregroundStyle(Palette.line)
                AxisValueLabel().foregroundStyle(Palette.text3)
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(Palette.text3)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case let .active(location):
                            guard let frame = proxy.plotFrame else { return }
                            let x = location.x - geometry[frame].origin.x
                            guard let date: Date = proxy.value(atX: x) else { return }
                            hovered = points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
                        case .ended:
                            hovered = nil
                        }
                    }
            }
        }
        .accessibilityLabel("Free space over time")
        .accessibilityValue("From \(Fmt.bytes(points.first?.available ?? 0)) to \(Fmt.bytes(points.last?.available ?? 0))")
    }

    func caption(first: VolumeReading, last: VolumeReading) -> String {
        let change = last.available - first.available
        let direction = change >= 0 ? String(localized: "\(Fmt.bytes(change)) more") : String(localized: "\(Fmt.bytes(-change)) less")
        return String(localized: "\(direction) free than on \(Fmt.date(first.date)). Measured only while Mac Cleaner is open, so gaps are normal.")
    }
}
