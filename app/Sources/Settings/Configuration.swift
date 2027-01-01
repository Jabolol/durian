import Foundation
import TOML

@Observable
package final class Configuration {
    package let file: URL
    package private(set) var problem: String?

    private var current = Preferences()

    package init(file: URL) {
        self.file = file
        reload()
    }

    package var settings: Preferences {
        get { current }
        set {
            current = newValue
            attempt(save)
        }
    }

    package var data: URL {
        let path = settings.data ?? "~/.local/share/durian"
        return URL(filePath: (path as NSString).expandingTildeInPath)
    }

    package func reset() { settings = Preferences() }

    package func follow() async {
        let folders = Set([file, target].map { $0.deletingLastPathComponent() })
        for await _ in changes(in: Array(folders)) { reload() }
    }

    private var target: URL { file.resolvingSymlinksInPath() }

    private func reload() {
        let exists = FileManager.default.fileExists(
            atPath: file.path(percentEncoded: false))
        attempt {
            current = exists
                ? try TOMLDecoder().decode(Preferences.self, from: Data(contentsOf: file))
                : Preferences()
        }
    }

    private func save() throws {
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        let encoder = TOMLEncoder()
        encoder.outputFormatting = .sortedKeys
        try encoder.encode(current).write(to: target, options: .atomic)
    }

    private func attempt(_ step: () throws -> Void) {
        do {
            try step()
            problem = nil
        } catch {
            problem = (error as? TOMLDecodingError)?.description
                ?? error.localizedDescription
        }
    }
}
