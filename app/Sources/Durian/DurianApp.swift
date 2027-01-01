import Settings
import SwiftUI

@main
struct DurianApp: App {
    @State private var library = Library()
    @State private var player = Player()
    @State private var configuration = Configuration(
        file: UserDefaults.standard.string(forKey: "config")
            .map { URL(filePath: $0) }
            ?? .homeDirectory.appending(path: ".config/durian/config.toml"))

    var body: some Scene {
        Window("Library", id: "library") {
            GamesView()
                .environment(library)
                .environment(player)
                .environment(configuration)
                .task { await configuration.follow() }
        }
        .defaultSize(width: 1240, height: 880)
        .commands {
            GameCommands(
                library: library, player: player, configuration: configuration)
        }

        Window("Problem Report", id: "report") {
            Report { player.play($0, with: configuration.file) }
            .environment(player)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView()
                .environment(library)
                .environment(configuration)
        }
    }
}
