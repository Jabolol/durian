import SwiftUI

struct Welcome: View {
    let isEmpty: Bool

    @Environment(Library.self) private var library

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 144, height: 144)
                .accessibilityHidden(true)
            Text(isEmpty ? "No Games Here Yet" : "Welcome to Durian")
                .font(.largeTitle.bold())
            Text(
                isEmpty
                    ? "Games you put into this folder show up here."
                    : "Choose the folder with your games, or drag it here."
            )
            .font(.title3)
            .foregroundStyle(.secondary)
            Button("Choose Folder…") { library.isAdding = true }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .padding(.top, 16)
        }
        .multilineTextAlignment(.center)
        .padding(48)
    }
}
