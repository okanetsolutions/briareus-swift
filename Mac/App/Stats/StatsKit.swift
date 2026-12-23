// The Resources screens' pieces: a figure's tile with its gauge, a chart of the last hour and a row of figures. They draw
// StatsLogic's values; the tone of a gauge and the slot of a line are decided there.
import Charts
import SwiftUI

/// The last hour as lines on one axis, with a legend naming each line and its latest value.
struct StatsChartView: View {
    var chart: StatsChart
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Text(chart.title).font(Theme.subheadlineSemibold).foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                    ForEach(chart.series) { s in
                        HStack(spacing: 4) {
                            Circle().fill(Theme.series(s.slot)).frame(width: 8, height: 8)
                            Text("\(s.label) \(s.latest)").font(Theme.caption).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                }
                if chart.plots {
                    StatsLines(chart: chart).frame(height: 140)
                } else {
                    Text("The history fills in as the server samples.").font(Theme.footnote).foregroundStyle(Theme.muted)
                }
            }
        }
    }
}

private struct StatsLines: View {
    var chart: StatsChart
    var body: some View {
        let unit = chart.series.first ?? StatsSeries(id: "", label: "", unit: .percent, points: [], slot: 0)
        Chart {
            ForEach(chart.series) { s in
                ForEach(s.points, id: \.at) { p in
                    LineMark(x: .value("Time", p.at), y: .value(s.label, p.value), series: .value("Series", "\(s.id):\(p.segment)"))
                        .foregroundStyle(Theme.series(s.slot))
                        .interpolationMethod(.monotone)
                }
                ForEach(s.isolatedPoints, id: \.at) { p in
                    PointMark(x: .value("Time", p.at), y: .value(s.label, p.value))
                        .foregroundStyle(Theme.series(s.slot))
                }
            }
        }
        .chartLegend(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(unit.axis(d)).font(Theme.caption2) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour().minute())
            }
        }
        .accessibilityLabel(chart.title)
        .accessibilityValue(chart.series.map { "\($0.label) \($0.latest)" }.joined(separator: ", "))
    }
}
