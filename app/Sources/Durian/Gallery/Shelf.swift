import SwiftUI

struct Shelf: View {
    let games: [Game]
    @Binding var columns: Int
    let play: (Game) -> Void

    nonisolated private static let side: CGFloat = 116
    nonisolated private static let gap: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Library").font(.title2.bold())
            if games.isEmpty {
                ContentUnavailableView.search
            } else {
                grid
            }
        }
        .padding(.horizontal, 40)
        .padding(.bottom, 36)
    }

    private var grid: some View {
        LazyVGrid(
            columns: [
                GridItem(
                    .adaptive(minimum: Self.side, maximum: Self.side),
                    spacing: Self.gap, alignment: .top)
            ],
            alignment: .leading, spacing: 24
        ) {
            ForEach(games) { game in
                Tile(game: game, side: Self.side) { play(game) }
            }
        }
        .onGeometryChange(for: Int.self) { proxy in
            max(1, Int((proxy.size.width + Self.gap) / (Self.side + Self.gap)))
        } action: {
            columns = $0
        }
    }
}

private struct Tile: View {
    let game: Game
    let side: CGFloat
    let play: () -> Void

    @Environment(Library.self) private var library

    private var isSelected: Bool { library.selected?.id == game.id }

    var body: some View {
        VStack(spacing: 10) {
            Icon(game: game, side: side)
                .padding(5)
                .overlay {
                    RoundedRectangle(cornerRadius: side * 0.22 + 5, style: .continuous)
                        .strokeBorder(.tint, lineWidth: 3)
                        .opacity(isSelected ? 1 : 0)
                }
                .padding(-5)
            Text(game.title)
                .font(.callout)
                .foregroundStyle(isSelected ? .primary : .secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(width: side)
        .contentShape(.rect)
        .simultaneousGesture(TapGesture(count: 2).onEnded(play))
        .simultaneousGesture(TapGesture().onEnded { library.selection = game.id })
        .contextMenu {
            if game.about != nil {
                Button("Play", action: play)
            }
            Button("Show in Finder", action: game.showInFinder)
            if library.places.contains(game.file) {
                Divider()
                Button("Remove from Library") {
                    library.remove(game.file)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { library.selection = game.id }
        .accessibilityAction(named: "Play", play)
    }
}
