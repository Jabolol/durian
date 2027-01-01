import SwiftUI

package struct GeneralPane: View {
    @Bindable private var configuration: Configuration
    private let isPlaying: Bool

    private static let widths = [960, 1280, 1600, 1920, 2560]

    package init(configuration: Configuration, isPlaying: Bool = false) {
        self.configuration = configuration
        self.isPlaying = isPlaying
    }

    package var body: some View {
        Form {
            if let problem = configuration.problem {
                notice(problem)
            }
            Group {
                Section {
                    frameRate
                    saving
                    if configuration.settings.power != .full {
                        resolution
                    }
                    row("Full Screen") {
                        Toggle("Full Screen", isOn: $configuration.settings.fullScreen ?? false)
                            .toggleStyle(.switch)
                    }
                    row("Performance Overlay") {
                        Toggle("Performance Overlay", isOn: $configuration.settings.hud ?? false)
                            .toggleStyle(.switch)
                    }
                    .help("Press ⌘P in a game to show or hide it.")
                    LabeledContent("Volume") {
                        VolumeSlider(volume: $configuration.settings.volume ?? 100)
                    }
                    windowSize
                } footer: {
                    if isPlaying {
                        Text("A new frame rate applies when you start the game again.")
                    }
                }
                if !isPlaying {
                    DataFolder(configuration: configuration)
                }
            }
            .disabled(configuration.problem != nil)
        }
    }

    private var frameRate: some View {
        row("Frame Rate") {
            Picker("Frame Rate", selection: $configuration.settings.fps ?? 60) {
                Text("60 fps").tag(60)
                Text("120 fps").tag(120)
            }
            .pickerStyle(.segmented)
        }
    }

    private var saving: some View {
        row("Save Energy") {
            Picker("Save Energy", selection: $configuration.settings.power ?? .automatic) {
                ForEach(Power.allCases, id: \.self) { Text($0.name).tag($0) }
            }
        }
        .help("Games run at 60 frames per second while they save energy.")
    }

    private var resolution: some View {
        row("While Saving Energy") {
            Picker("While Saving Energy", selection: $configuration.settings.savingResolution ?? 1080) {
                Text("Sharper Picture").tag(1080)
                Text("Longer Battery Life").tag(720)
            }
        }
        .help("Games draw at 1080p for a sharper picture, or at 720p for longer battery life.")
    }

    private var windowSize: some View {
        let width = $configuration.settings.width ?? 1280
        let widths = Set(Self.widths + [width.wrappedValue]).sorted()
        return row("Window Size") {
            Picker("Window Size", selection: width) {
                ForEach(widths, id: \.self) { points in
                    Text(verbatim: "\(points) × \(points * 9 / 16)").tag(points)
                }
            }
        }
    }

    private func row(
        _ title: LocalizedStringKey, @ViewBuilder control: () -> some View
    ) -> some View {
        LabeledContent(title) { control().labelsHidden().fixedSize() }
    }

    private func notice(_ problem: String) -> some View {
        HStack {
            Label("The settings are damaged.", systemImage: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
                .help(problem)
            Spacer()
            Button("Reset", action: configuration.reset)
        }
        .font(.callout)
    }
}
