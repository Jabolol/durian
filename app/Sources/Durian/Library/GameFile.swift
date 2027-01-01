import Foundation

nonisolated struct GameFile: Hashable, Sendable {
    let url: URL
    let changed: Date?
    let size: Int?

    private static let extensions: Set = ["dxci", "nro", "xci"]
    private static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .contentModificationDateKey, .fileSizeKey,
    ]

    @concurrent static func all(in places: [URL]) async -> Set<GameFile> {
        Set(places.flatMap(files))
    }

    private static func files(in place: URL) -> [GameFile] {
        if let file = GameFile(place) { return [file] }
        let inside = FileManager.default.enumerator(
            at: place, includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants])
        return (inside?.compactMap { $0 as? URL } ?? [])
            .filter { extensions.contains($0.pathExtension.lowercased()) }
            .compactMap(GameFile.init)
    }

    private init?(_ url: URL) {
        guard let values = try? url.resourceValues(forKeys: Self.keys),
            values.isDirectory != true
        else { return nil }
        self.url = url.standardizedFileURL
        changed = values.contentModificationDate
        size = values.fileSize
    }
}
