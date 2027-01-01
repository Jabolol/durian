import Charts
import SwiftUI

struct Figure {
    let name: LocalizedStringKey
    var color: Color?
    let value: Double
    var unit = ""
    var digits = 0
}

struct Graph<Marks: ChartContent>: View {
    let title: LocalizedStringKey
    let figures: [Figure]
    let history: History
    let marks: [Double]
    let unit: String
    @Binding var selection: Int?
    @ChartContentBuilder let content: () -> Marks

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(period)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            HStack(spacing: 8) {
                ForEach(figures.indices, id: \.self) { tile(of: figures[$0]) }
            }
            chart
        }
    }

    private var period: LocalizedStringKey {
        if let selection, let last = history.readings.last {
            return "\(last.id - selection) seconds ago"
        }
        return "Last \(history.readings.count) seconds"
    }

    private func tile(of figure: Figure) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                if let color = figure.color {
                    Circle().fill(color).frame(width: 8, height: 8)
                }
                Text(figure.name).foregroundStyle(.secondary)
            }
            .font(.caption)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(figure.value, format: .number.precision(.fractionLength(figure.digits)))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                Text(figure.unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chart: some View {
        Chart {
            content()
            if let selection {
                RuleMark(x: .value("Second", selection))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXScale(domain: history.span)
        .chartYScale(domain: 0...(marks.last ?? 1))
        .chartXAxis { seconds }
        .chartYAxis { values }
        .chartXSelection(value: $selection)
        .frame(height: 92)
    }

    private var seconds: some AxisContent {
        let last = history.span.upperBound
        let step = history.span.count > 60 ? 30 : 10
        return AxisMarks(values: Array(stride(from: last, to: history.span.lowerBound, by: -step)))
        {
            let second = last - ($0.as(Int.self) ?? last)
            AxisValueLabel(anchor: .top) {
                Text(second == 0 ? "now" : "−\(second) s")
            }
        }
    }

    private var values: some AxisContent {
        AxisMarks(position: .trailing, values: marks) {
            let value = $0.as(Double.self) ?? 0
            AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                .foregroundStyle(.white.opacity(0.12))
            AxisValueLabel {
                Text(value == marks.last ? "\(Int(value)) \(unit)" : "\(Int(value))")
            }
        }
    }
}
