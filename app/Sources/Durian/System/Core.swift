import Foundation
import TOML

nonisolated enum Core {
    struct Refusal: LocalizedError {
        let errorDescription: String?
    }

    static func process(_ arguments: [String], output: Any, errors: Any) -> Process {
        let process = Process()
        process.executableURL = Bundle.main.bundleURL
            .appending(path: "Contents/Helpers/durian")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = errors
        return process
    }

    @concurrent static func describe(_ file: URL) async throws -> About {
        let output = Pipe()
        let errors = Pipe()
        let process = process(
            ["--describe", file.path(percentEncoded: false)],
            output: output, errors: errors)
        try process.run()
        let answer = try output.fileHandleForReading.readToEnd() ?? Data()
        let complaint = try errors.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Refusal(
                errorDescription: String(decoding: complaint, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return try TOMLDecoder().decode(About.self, from: answer)
    }
}
