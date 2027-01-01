import Settings
import SwiftUI

@Observable
final class History {
    struct Entry {
        let game: Game.ID
        let picture: CGImage?
        let played: Duration?
        let last: Date?
    }

    private(set) var entry: Entry?

    func follow(_ game: Game?, in data: URL) async {
        guard let game, let id = game.about?.id else { return entry = nil }
        let picture = data.appending(path: "pictures/\(id).heic")
        let played = data.appending(path: "played/\(id)")
        await read(game.id, picture, played)
        let folders = [picture, played].map { $0.deletingLastPathComponent() }
        for await _ in changes(in: folders) { await read(game.id, picture, played) }
    }

    private func read(_ game: Game.ID, _ picture: URL, _ played: URL) async {
        let image = await Self.decode(picture)
        let seconds = (try? String(contentsOf: played, encoding: .utf8)).flatMap(Int.init)
        let values = try? played.resourceValues(forKeys: [.contentModificationDateKey])
        guard !Task.isCancelled else { return }
        entry = Entry(
            game: game, picture: image, played: seconds.map(Duration.seconds),
            last: values?.contentModificationDate)
    }

    @concurrent nonisolated private static func decode(_ file: URL) async -> CGImage? {
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateWithURL(file as CFURL, nil)
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, options) }
    }
}
