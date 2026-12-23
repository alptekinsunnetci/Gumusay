// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFAudio
import DemucsAudio
import DemucsMLX
import Foundation

/// Splits a song into its stems and ends:
///
///   gumusay-ai separate --model <name> --models <folder> --output <folder>
///                       [--download] <audio file>
///
/// The model is read from the models folder. Only with --download, which the
/// app adds after the user has agreed, is a missing one fetched. The output
/// folder appears when all of its files are complete.
///
/// Standard output has one JSON object per line: "downloading" and
/// "separating" with a "fraction", then "finished" with the "stems", or
/// "failed" with a "message", or "unreadable" if macOS cannot read the audio
/// file. A cancelled job just ends. It is cancelled by
/// SIGTERM, and when the program that started it has gone.
@main
struct Service {
    static func main() async {
        let job = Task { try await separate(Options(CommandLine.arguments.dropFirst())) }
        let sources = cancelOnTermination(job)
        defer { sources.forEach { $0.cancel() } }
        do {
            let (stems, statistics) = try await job.value
            report(["event": "finished", "stems": stems, "seconds": statistics.elapsedSeconds, "speed": statistics.rtfx])
        } catch {
            if job.isCancelled { _exit(2) }
            report(["event": "failed", "message": error.localizedDescription])
            exit(1)
        }
    }

    private static func separate(_ options: Options) async throws -> ([String], InferenceStatistics) {
        guard (try? AVAudioFile(forReading: options.input)) != nil else {
            report(["event": "unreadable"])
            _exit(1)
        }
        let separator = try await Separator.load(
            model: options.model, cacheDirectory: options.models, download: options.download ? .ifMissing : .never
        ) { report(["event": "downloading", "fraction": $0.fractionCompleted]) }
        report(["event": "separating", "fraction": 0.0])
        let result = try await DemucsAudio.separate(options.input, using: separator) {
            report(["event": "separating", "fraction": $0.fractionCompleted])
        }

        let files = FileManager.default
        let partial = options.output.deletingLastPathComponent().appending(path: ".partial-\(UUID().uuidString)")
        defer { try? files.removeItem(at: partial) }
        try files.createDirectory(at: partial, withIntermediateDirectories: true)
        // Floating point: a stem can be louder than full scale where the song is not.
        try DemucsAudio.export(result, to: partial, format: .wav(.float32))
        try Task.checkCancellation()
        try? files.removeItem(at: options.output)
        try files.moveItem(at: partial, to: options.output)
        return (result.sources, result.statistics)
    }

    private static func cancelOnTermination(_ job: Task<([String], InferenceStatistics), Error>) -> [any DispatchSourceProtocol] {
        let cancel: @Sendable () -> Void = {
            job.cancel()
            // The model stops between two passages; do not wait for long.
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { _exit(2) }
        }
        signal(SIGTERM, SIG_IGN) // the source below takes over
        let terminated = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        let orphaned = DispatchSource.makeProcessSource(identifier: getppid(), eventMask: .exit, queue: .global())
        terminated.setEventHandler(handler: cancel)
        orphaned.setEventHandler(handler: cancel)
        terminated.resume()
        orphaned.resume()
        return [terminated, orphaned]
    }

    private static func report(_ message: [String: Any]) {
        guard var line = try? JSONSerialization.data(withJSONObject: message, options: [.sortedKeys]) else { return }
        line.append(0x0A)
        try? FileHandle.standardOutput.write(contentsOf: line)
    }
}

private struct Options {
    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    let model: DemucsModel
    let models, output, input: URL
    let download: Bool

    init(_ arguments: ArraySlice<String>) throws {
        var arguments = arguments
        guard arguments.popFirst() == "separate" else { throw Problem("unknown job") }
        var values: [String: String] = [:]
        var download = false
        var files: [String] = []
        while let argument = arguments.popFirst() {
            switch argument {
            case "--download": download = true
            case "--model", "--models", "--output": values[argument] = arguments.popFirst()
            default: files.append(argument)
            }
        }
        guard let name = values["--model"], let model = DemucsModel(rawValue: name) else { throw Problem("unknown model") }
        guard let models = values["--models"], let output = values["--output"], files.count == 1 else {
            throw Problem("--models, --output and one audio file are needed")
        }
        self.model = model
        self.models = URL(filePath: models)
        self.output = URL(filePath: output)
        input = URL(filePath: files[0])
        self.download = download
    }
}
