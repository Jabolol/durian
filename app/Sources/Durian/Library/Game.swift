import SwiftUI

nonisolated struct About: Decodable, Hashable, Sendable {
    let id: String
    let title: String
    let publisher: String
    let version: String
    let icon: String?
}

struct Game: Identifiable {
    let source: GameFile
    let about: About?
    let detail: String
    let icon: CGImage?

    init(_ source: GameFile, about: About?, detail: String) {
        self.source = source
        self.about = about
        self.detail = detail
        icon = about?.icon
            .flatMap { Data(base64Encoded: $0) }
            .flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    var id: URL { file }
    var file: URL { source.url }

    var title: String {
        guard let title = about?.title, !title.isEmpty else {
            return file.deletingPathExtension().lastPathComponent
        }
        return title
    }

    var colors: [Color] {
        guard let about else { return [Color(white: 0.6), Color(white: 0.4)] }
        let seed = about.id.utf8.reduce(5381) { ($0 &* 33 &+ Int($1)) & 0xffff }
        let hue = Double(seed % 360) / 360
        return [
            Color(hue: hue, saturation: 0.45, brightness: 0.95),
            Color(hue: hue, saturation: 0.75, brightness: 0.65),
        ]
    }

    func showInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }
}
