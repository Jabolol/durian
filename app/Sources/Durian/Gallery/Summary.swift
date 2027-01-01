import SwiftUI

struct Summary: View {
    let game: Game
    let history: History.Entry?
    let play: () -> Void

    @Environment(Player.self) private var player

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(game.title)
                        .font(.largeTitle.bold())
                        .lineLimit(1)
                    Text(game.detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 10) { actions }.controlSize(.extraLarge)
            }
            HStack(spacing: 0) { facts }.frame(height: 44)
        }
        .padding(.horizontal, 40)
        .padding(.top, 12)
        .padding(.bottom, 36)
    }

    @ViewBuilder private var actions: some View {
        if game.about == nil {
            Button("Show in Finder", action: game.showInFinder)
                .buttonStyle(.glass)
        } else if player.current == game.id {
            Button("Quit Game", action: player.quit)
                .buttonStyle(.glass)
            main("Return to Game", player.show)
        } else {
            main("Play", play).disabled(player.current != nil)
        }
    }

    private func main(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "play.fill").frame(minWidth: 90)
        }
        .buttonStyle(.glassProminent)
    }

    @ViewBuilder private var facts: some View {
        if let about = game.about {
            Fact(name: "Time Played", value: played)
            Divider()
            Fact(name: "Last Played", value: last)
            Divider()
            Fact(name: "Version", value: about.version.isEmpty ? "–" : about.version)
            Divider()
        }
        Fact(name: "Format", value: game.file.pathExtension.uppercased())
        Divider()
        Fact(name: "Size", value: size)
        if let about = game.about {
            Divider()
            Fact(name: "ID", value: about.id)
        }
    }

    private var played: String {
        guard let played = history?.played else { return "–" }
        guard played >= .seconds(60) else { return "Under 1 min" }
        return played.formatted(
            .units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    private var last: String {
        guard let last = history?.last else { return "Never" }
        let format = DateFormatter()
        format.dateStyle = .medium
        format.doesRelativeDateFormatting = true
        return format.string(from: last)
    }

    private var size: String {
        game.source.size.map { Int64($0).formatted(.byteCount(style: .file)) } ?? "–"
    }
}

private struct Fact: View {
    let name: String
    let value: String

    var body: some View {
        VStack(spacing: 5) {
            Text(name)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .fontWeight(.semibold)
                .monospacedDigit()
                .textSelection(.enabled)
        }
        .lineLimit(1)
        .fixedSize()
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
