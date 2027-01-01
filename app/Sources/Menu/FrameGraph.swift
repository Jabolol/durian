import Charts
import SwiftUI

struct FrameGraph: View {
    let history: History
    @Binding var selection: Int?

    var body: some View {
        Graph(
            title: "Frames", figures: figures, history: history,
            marks: [0, top / 2, top], unit: "fps", selection: $selection
        ) {
            ForEach(history.readings) { reading in
                shaders(in: reading)
                AreaMark(
                    x: .value("Second", reading.id),
                    y: .value("Average", min(reading.rate, top))
                )
                .foregroundStyle(Color.frames.opacity(0.12))
                LineMark(
                    x: .value("Second", reading.id),
                    y: .value("Average", min(reading.rate, top))
                )
                .foregroundStyle(Color.frames)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                drop(in: reading)
            }
        }
    }

    private func drop(in reading: Reading) -> some ChartContent {
        RuleMark(
            x: .value("Second", reading.id),
            yStart: .value("Slowest", min(reading.slowest, reading.rate, top)),
            yEnd: .value("Average", min(reading.rate, top))
        )
        .foregroundStyle(Color.drops)
        .lineStyle(StrokeStyle(lineWidth: 2))
        .opacity(reading.slowest < reading.rate * 0.9 ? 1 : 0)
    }

    private func shaders(in reading: Reading) -> some ChartContent {
        RuleMark(
            x: .value("Second", reading.id),
            yStart: .value("Base", 0),
            yEnd: .value("New Shaders", top * 0.08)
        )
        .foregroundStyle(Color.shaders)
        .lineStyle(StrokeStyle(lineWidth: 2))
        .opacity(reading.shaders > 0 ? 1 : 0)
    }

    private var top: Double {
        history.highest(of: \.rate) > 70 ? 120 : 60
    }

    private var figures: [Figure] {
        let chosen = history.reading(at: selection)
        return [
            Figure(
                name: "Average", color: .frames,
                value: chosen?.rate ?? history.average(of: \.rate), unit: "fps"),
            Figure(
                name: "Slowest", color: .drops,
                value: chosen?.slowest ?? history.lowest(of: \.slowest), unit: "fps"),
            Figure(
                name: "New Shaders", color: .shaders,
                value: chosen?.shaders ?? history.sum(of: \.shaders)),
        ]
    }
}
