import Settings
import SwiftUI

@Observable
final class Library {
    private(set) var games: [Game] = []
    private(set) var isReading = true
    private(set) var places: [URL] {
        didSet {
            UserDefaults.standard.set(
                places.map { $0.path(percentEncoded: false) }, forKey: "places")
        }
    }

    var isAdding = false
    var selection: Game.ID? {
        didSet {
            UserDefaults.standard.set(
                selection?.path(percentEncoded: false), forKey: "selection")
        }
    }

    private var awaited: URL?
    private var known: [GameFile: Game] = [:]

    init() {
        places = (UserDefaults.standard.stringArray(forKey: "places") ?? [])
            .map { URL(filePath: $0) }
        selection = UserDefaults.standard.string(forKey: "selection")
            .map { URL(filePath: $0) }
    }

    var selected: Game? { games.first { $0.id == selection } ?? games.first }

    func add(_ new: [URL]) {
        let files = new.map(\.standardizedFileURL)
        awaited = files.first
        places += files.filter { !places.contains($0) }
    }

    func move(_ step: Int, in games: [Game]) {
        guard let index = games.firstIndex(where: { $0.id == selected?.id }) else {
            selection = games.first?.id
            return
        }
        if games.indices.contains(index + step) { selection = games[index + step].id }
    }

    func remove(_ place: URL) {
        places.removeAll { $0 == place }
    }

    func follow() async {
        await read()
        for await _ in changes(in: places) { await read() }
    }

    private func read() async {
        let files = await GameFile.all(in: places)
        let fresh = files.filter { known[$0] == nil }
        isReading = !fresh.isEmpty
        await withTaskGroup(of: Game.self) { group in
            for (index, file) in fresh.enumerated() {
                if index >= 4, let game = await group.next() { known[game.source] = game }
                group.addTask { await Self.open(file) }
            }
            for await game in group { known[game.source] = game }
        }
        guard !Task.isCancelled else { return }
        known = known.filter { files.contains($0.key) }
        games = known.values.sorted(by: Self.isBefore)
        isReading = false
        if let awaited, games.contains(where: { $0.id == awaited }) {
            selection = awaited
        }
        awaited = nil
    }

    private static func open(_ file: GameFile) async -> Game {
        do {
            let about = try await Core.describe(file.url)
            return Game(file, about: about, detail: about.publisher)
        } catch {
            return Game(file, about: nil, detail: error.localizedDescription)
        }
    }

    private static func isBefore(_ left: Game, _ right: Game) -> Bool {
        if (left.about == nil) != (right.about == nil) { return right.about == nil }
        return left.title.localizedStandardCompare(right.title) == .orderedAscending
    }
}
