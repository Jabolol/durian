import SwiftUI

struct DataFolder: View {
    @Bindable var configuration: Configuration

    @State private var isChoosing = false

    var body: some View {
        Section {
            HStack {
                Text("Save Data").fixedSize()
                Spacer()
                Text(configuration.data.abbreviated)
                    .foregroundStyle(.secondary)
                    .truncationMode(.middle)
                    .lineLimit(1)
                Button("Show in Finder") { NSWorkspace.shared.open(configuration.data) }
                    .disabled(!configuration.data.isReachable)
                    .fixedSize()
                Button("Choose…") { isChoosing = true }
                    .fixedSize()
            }
        } footer: {
            Text("Saves, pictures and play time are in this folder. They stay there when you choose another one.")
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) {
            if case .success(let url) = $0 {
                configuration.settings.data = url.path(percentEncoded: false)
            }
        }
    }
}

extension URL {
    package var abbreviated: String {
        (path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
    }

    fileprivate var isReachable: Bool {
        (try? checkResourceIsReachable()) ?? false
    }
}
