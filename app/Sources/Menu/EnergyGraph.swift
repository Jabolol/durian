import Charts
import SwiftUI

struct EnergyGraph: View {
    let history: History
    @Binding var selection: Int?

    var body: some View {
        Graph(
            title: "Energy", figures: figures, history: history,
            marks: marks, unit: "W", selection: $selection
        ) {
            ForEach(history.readings) { reading in
                let game = reading.graphics + reading.core
                let all = game + reading.compiler
                layer("GPU", at: reading.id, from: 0, to: reading.graphics)
                    .foregroundStyle(Color.graphics)
                layer("CPU", at: reading.id, from: reading.graphics, to: game)
                    .foregroundStyle(Color.core)
                layer("Shaders", at: reading.id, from: game, to: all)
                    .foregroundStyle(Color.shaders)
                layer("Rest", at: reading.id, from: all, to: all + reading.rest)
                    .foregroundStyle(Color.rest)
            }
        }
    }

    private func layer(
        _ name: String, at second: Int, from start: Double, to end: Double
    ) -> some ChartContent {
        AreaMark(
            x: .value("Second", second),
            yStart: .value("From", start),
            yEnd: .value("To", end),
            series: .value("Part", name))
    }

    private var marks: [Double] {
        let highest = max(history.highest(of: \.system), 1)
        let step = [1, 2, 5, 10, 20, 50].first { $0 * 3 >= highest } ?? 100
        return Array(stride(from: 0, through: (highest / step).rounded(.up) * step, by: step))
    }

    private var figures: [Figure] {
        [
            figure("Whole Mac", nil, \.system),
            figure("Game GPU", .graphics, \.graphics),
            figure("Game CPU", .core, \.core),
            figure("Shaders", .shaders, \.compiler),
            figure("Rest", .rest, \.rest),
        ]
    }

    private func figure(
        _ name: LocalizedStringKey, _ color: Color?, _ value: KeyPath<Reading, Double>
    ) -> Figure {
        let chosen = history.reading(at: selection)?[keyPath: value]
        return Figure(
            name: name, color: color, value: chosen ?? history.average(of: value),
            unit: "W", digits: 1)
    }
}
