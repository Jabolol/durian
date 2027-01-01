import AppKit

@Observable
final class Player {
    struct Failure {
        let date = Date.now
        let game: Game
        let log: String
    }

    private(set) var current: Game.ID?
    private(set) var failure: Failure?

    private var process: Process?

    func play(_ game: Game, with configuration: URL) {
        guard current == nil else { return show() }
        current = game.id
        failure = nil
        Task {
            do {
                try await run(game, configuration)
            } catch {
                failure = Failure(game: game, log: error.localizedDescription)
            }
            process = nil
            current = nil
            NSApp.activate()
        }
    }

    func show() {
        guard let application else { return }
        NSApp.yieldActivation(to: application)
        application.activate(from: .current)
    }

    func quit() {
        application?.terminate()
    }

    private var application: NSRunningApplication? {
        process.flatMap {
            NSRunningApplication(processIdentifier: $0.processIdentifier)
        }
    }

    private func run(_ game: Game, _ configuration: URL) async throws {
        let log = FileManager.default.temporaryDirectory
            .appending(path: "durian.log")
        try Data().write(to: log)
        let output = try FileHandle(forWritingTo: log)
        let paths = [configuration, game.file].map { $0.path(percentEncoded: false) }
        let process = Core.process(["--config"] + paths, output: output, errors: output)
        self.process = process
        let (ended, end) = AsyncStream<Int32>.makeStream()
        process.terminationHandler = {
            end.yield($0.terminationStatus)
            end.finish()
        }
        try process.run()
        for await status in ended where status != 0 {
            failure = Failure(game: game, log: tail(of: log))
        }
    }

    private func tail(of log: URL) -> String {
        let text = (try? Data(contentsOf: log, options: .mappedIfSafe)) ?? Data()
        return String(decoding: text.suffix(4096), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
