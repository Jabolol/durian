import SwiftUI

struct Report: View {
    let play: (Game) -> Void

    @Environment(Player.self) private var player
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        if let failure = player.failure {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 16) {
                    badge(of: failure.game)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("“\(failure.game.title)” quit unexpectedly.")
                            .font(.headline)
                        Text("Click Play Again to start the game from the beginning. The report shows what the game was doing.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 4)
                }
                field(text(of: failure))
                HStack {
                    Button("Copy Report") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text(of: failure), forType: .string)
                    }
                    Spacer()
                    Button("Close", role: .cancel) { close() }
                        .keyboardShortcut(.cancelAction)
                    Button("Play Again") {
                        close()
                        play(failure.game)
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 740)
        }
    }

    private func text(of failure: Player.Failure) -> String {
        """
        Game:     \(failure.game.title) \(failure.game.about?.version ?? "")
        Date:     \(failure.date.formatted(date: .abbreviated, time: .standard))
        System:   macOS, \(ProcessInfo.processInfo.operatingSystemVersionString)

        \(failure.log.isEmpty ? "The game left no message." : failure.log)
        """
    }

    private func close() {
        dismissWindow(id: "report")
    }

    private func badge(of game: Game) -> some View {
        Icon(game: game, side: 64)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 28))
                    .shadow(radius: 1)
                    .offset(x: 8, y: 6)
            }
            .accessibilityHidden(true)
    }

    private func field(_ text: String) -> some View {
        ScrollView([.horizontal, .vertical]) {
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize()
                .padding(10)
        }
        .defaultScrollAnchor(.topLeading)
        .frame(height: 260)
        .background(.background)
        .border(.separator)
    }
}
