import Settings
import SwiftUI

struct Pause: View {
    let title: String
    let stored: Double
    let history: History
    let configuration: Configuration
    @Bindable var navigation: Navigation

    @State private var selection: Int?

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
            Group {
                if navigation.showsSettings {
                    SettingsPage(
                        configuration: configuration, close: navigation.goBack)
                } else {
                    ViewThatFits(in: .vertical) {
                        overview(showsGraphs: true)
                        overview(showsGraphs: false)
                    }
                }
            }
            .glassEffect(.regular.tint(.black.opacity(0.45)), in: .rect(cornerRadius: 26))
            .padding(16)
        }
        .animation(.snappy, value: navigation.showsSettings)
        .preferredColorScheme(.dark)
        .task { await configuration.follow() }
    }

    private func overview(showsGraphs: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title2.bold()).lineLimit(1)
                Text("Paused").foregroundStyle(.secondary)
            }
            if showsGraphs {
                Divider()
                FrameGraph(history: history, selection: $selection)
                Divider()
                EnergyGraph(history: history, selection: $selection)
                battery
            }
            Divider()
            row("Settings", "chevron.right") {
                navigation.showsSettings = true
            }
            Divider()
            row("Full Screen", "arrow.up.left.and.arrow.down.right") {
                NSApp.keyWindow?.toggleFullScreen(nil)
            }
            Divider()
            HStack {
                Button("Quit", role: .destructive) { NSApp.terminate(nil) }
                    .buttonStyle(.glass)
                Spacer()
                Button("Resume", action: navigation.goBack)
                    .buttonStyle(.glassProminent)
            }
            .controlSize(.large)
        }
        .padding(22)
        .frame(width: 420)
    }

    @ViewBuilder private var battery: some View {
        let watts = history.median(of: \.system, last: 60)
        if stored > 0, watts > 0 {
            let left = Duration.seconds(stored / watts * 3600)
            HStack {
                Text("Battery Lasts").foregroundStyle(.secondary)
                Spacer()
                Text(left, format: .units(allowed: [.hours, .minutes], width: .abbreviated))
                    .monospacedDigit()
            }
            .help("At the typical energy use of the last minute.")
        }
    }

    private func row(
        _ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Image(systemName: symbol).foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
