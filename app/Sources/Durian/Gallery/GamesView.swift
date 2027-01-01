import Settings
import SwiftUI

struct GamesView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Configuration.self) private var configuration
    @Environment(\.openWindow) private var openWindow
    @State private var history = History()
    @State private var search = ""
    @State private var columns = 1
    @State private var isTargeted = false
    @FocusState private var isFocused: Bool

    private var found: [Game] {
        guard !search.isEmpty else { return library.games }
        return library.games.filter { $0.title.localizedStandardContains(search) }
    }

    var body: some View {
        @Bindable var library = library
        page
            .toolbar {
                Button("Add Games", systemImage: "plus") { library.isAdding = true }
                SettingsLink()
            }
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .gameImporter(isPresented: $library.isAdding, adding: library.add)
            .task(id: player.current == nil ? library.places : nil) {
                if player.current == nil { await library.follow() }
            }
            .task(id: [library.selected?.id, configuration.data]) {
                await history.follow(library.selected, in: configuration.data)
            }
            .task { await Gamepad.follow(move: move) { play(library.selected) } }
            .onChange(of: player.failure?.date) {
                if player.failure != nil { openWindow(id: "report") }
            }
    }

    private var page: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minWidth: 720, minHeight: 520)
            .overlay { if isTargeted { dropHint } }
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            .defaultFocus($isFocused, true)
            .onMoveCommand(perform: move)
            .onKeyPress(.return) {
                play(library.selected)
                return .handled
            }
            .dropDestination(for: URL.self) { urls, _ in
                library.add(urls)
                return true
            } isTargeted: {
                isTargeted = $0
            }
    }

    private var dropHint: some View {
        ContainerRelativeShape()
            .strokeBorder(.tint, lineWidth: 4)
            .background(.ultraThinMaterial)
            .overlay {
                Label("Add to Library", systemImage: "plus.circle.fill")
                    .font(.largeTitle.bold())
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }

    @ViewBuilder private var content: some View {
        if let game = library.selected, library.games.count == 1 {
            VStack(spacing: 0) {
                stage(game)
                summary(game)
            }
            .ignoresSafeArea(.container, edges: .top)
        } else if let game = library.selected {
            shelf(under: game)
        } else if library.isReading {
            ProgressView()
        } else {
            Welcome(isEmpty: !library.places.isEmpty)
        }
    }

    private func shelf(under game: Game) -> some View {
        ScrollViewReader { page in
            ScrollView {
                VStack(spacing: 0) {
                    stage(game)
                        .containerRelativeFrame(.vertical) { height, _ in
                            max(260, height * 0.52)
                        }
                    summary(game)
                    Shelf(games: found, columns: $columns, play: play)
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .onChange(of: library.selection) { page.scrollTo(library.selection) }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Games")
    }

    private func stage(_ game: Game) -> some View {
        Stage(game: game, picture: entry(of: game)?.picture)
    }

    private func summary(_ game: Game) -> some View {
        Summary(game: game, history: entry(of: game)) { play(game) }
    }

    private func entry(of game: Game) -> History.Entry? {
        history.entry.flatMap { $0.game == game.id ? $0 : nil }
    }

    private func play(_ game: Game?) {
        guard let game, game.about != nil else { return }
        library.selection = game.id
        player.play(game, with: configuration.file)
    }

    private func move(_ direction: MoveCommandDirection) {
        switch direction {
        case .left: library.move(-1, in: found)
        case .right: library.move(1, in: found)
        case .up: library.move(-columns, in: found)
        case .down: library.move(columns, in: found)
        @unknown default: break
        }
    }
}
