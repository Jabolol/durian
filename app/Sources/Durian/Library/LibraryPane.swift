import Settings
import SwiftUI

struct LibraryPane: View {
    @Environment(Library.self) private var library

    @State private var isChoosing = false

    var body: some View {
        Form {
            Section {
                ForEach(library.places, id: \.self) { place in
                    LabeledContent {
                        Button("Remove", systemImage: "minus.circle.fill") {
                            library.remove(place)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    } label: {
                        Label {
                            Text(place.lastPathComponent)
                            Text(place.deletingLastPathComponent().abbreviated)
                                .truncationMode(.middle)
                                .lineLimit(1)
                        } icon: {
                            Image(systemName: place.hasDirectoryPath ? "folder" : "doc")
                        }
                    }
                }
            } footer: {
                HStack {
                    Spacer()
                    Button("Add…") { isChoosing = true }
                }
            }
        }
        .gameImporter(isPresented: $isChoosing, adding: library.add)
    }
}
