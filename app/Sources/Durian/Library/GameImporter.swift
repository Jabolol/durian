import SwiftUI

extension View {
    func gameImporter(
        isPresented: Binding<Bool>, adding add: @escaping ([URL]) -> Void
    ) -> some View {
        fileImporter(
            isPresented: isPresented, allowedContentTypes: [.folder, .data],
            allowsMultipleSelection: true
        ) {
            if case .success(let urls) = $0 { add(urls) }
        }
    }
}
