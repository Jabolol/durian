import Settings
import SwiftUI

struct GameCommands: Commands {
    let library: Library
    let player: Player
    let configuration: Configuration

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Games…") {
                openWindow(id: "library")
                library.isAdding = true
            }
            .keyboardShortcut("o")
        }
        CommandMenu("Game") {
            Button("Play") {
                guard let game = library.selected else { return }
                player.play(game, with: configuration.file)
            }
            .keyboardShortcut("p")
            .disabled(library.selected?.about == nil || player.current != nil)
            Button("Show in Finder") {
                library.selected?.showInFinder()
            }
            .keyboardShortcut("r")
            .disabled(library.selected == nil)
        }
    }
}
