import SwiftUI

package struct KeyRows: View {
    @Bindable private var configuration: Configuration

    @State private var recording: Control.ID?

    package init(configuration: Configuration) {
        self.configuration = configuration
    }

    package var body: some View {
        section("Buttons", Control.buttons)
        section("Directional Pad", Control.pad)
        section("Left Stick", Control.leftStick)
        section("Right Stick", Control.rightStick)
    }

    private func section(_ title: LocalizedStringKey, _ controls: [Control]) -> some View {
        Section {
            ForEach(controls) { control in
                LabeledContent(control.title) {
                    KeyField(key: key(of: control), isRecording: isRecording(control))
                }
            }
        } header: {
            Text(title)
        }
    }

    private func key(of control: Control) -> Binding<String> {
        ($configuration.settings.keys ?? [:])[control.id] ?? control.standard
    }

    private func isRecording(_ control: Control) -> Binding<Bool> {
        Binding {
            recording == control.id
        } set: {
            recording = $0 ? control.id : nil
        }
    }
}

private struct KeyField: View {
    @Binding var key: String
    @Binding var isRecording: Bool

    var body: some View {
        Button { isRecording.toggle() } label: {
            Text(isRecording ? "Press a Key" : Key.label(of: key))
                .frame(minWidth: 84)
        }
        .buttonStyle(.bordered)
        .tint(isRecording ? .accentColor : nil)
        .contextMenu { Button("No Key") { key = "none" } }
        .task(id: isRecording) {
            guard isRecording, let pressed = await Key.next() else { return }
            if pressed != "escape" { key = pressed }
            isRecording = false
        }
    }
}
