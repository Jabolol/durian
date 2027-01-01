import Settings
import SwiftUI

struct SettingsView: View {
    @Environment(Configuration.self) private var configuration

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralPane(configuration: configuration).frame(height: 410)
            }
            Tab("Controls", systemImage: "keyboard") {
                Form { KeyRows(configuration: configuration) }
                    .disabled(configuration.problem != nil)
                    .frame(height: 480)
            }
            Tab("Library", systemImage: "folder") {
                LibraryPane().frame(height: 320)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
    }
}
