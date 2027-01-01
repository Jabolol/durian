import SwiftUI

struct VolumeSlider: View {
    @Binding var volume: Int

    @State private var draft: Double?

    var body: some View {
        Slider(
            value: Binding { draft ?? Double(volume) } set: { draft = $0 },
            in: 0...100
        ) {
            Text("Volume")
        } minimumValueLabel: {
            Image(systemName: "speaker.fill")
        } maximumValueLabel: {
            Image(systemName: "speaker.wave.3.fill")
        } onEditingChanged: { isEditing in
            guard !isEditing, let draft else { return }
            volume = Int(draft.rounded())
            self.draft = nil
        }
        .labelsHidden()
        .foregroundStyle(.secondary)
        .frame(width: 160)
    }
}
