import Settings
import SwiftUI

struct SettingsPage: View {
    let configuration: Configuration
    let close: () -> Void

    @State private var showsControls = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Back", systemImage: "chevron.left", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                Spacer()
                Picker("Settings", selection: $showsControls) {
                    Text("General").tag(false)
                    Text("Controls").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
            }
            .controlSize(.large)
            .padding([.horizontal, .top], 18)
            Group {
                if showsControls {
                    Form { KeyRows(configuration: configuration) }
                        .disabled(configuration.problem != nil)
                } else {
                    GeneralPane(configuration: configuration, isPlaying: true)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .frame(width: 480)
        .frame(maxHeight: 440)
    }
}
