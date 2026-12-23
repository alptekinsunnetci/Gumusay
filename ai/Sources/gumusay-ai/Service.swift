// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFAudio
import DemucsAudio
import DemucsMLX
import Foundation

/// Splits a song into its stems, or hears its notes, and ends:
///
///   gumusay-ai separate --model <name> --models <folder> --output <folder>
///                       [--download] <audio file>
///   gumusay-ai notes --models <folder> --output <file> [--download] <audio file>
///
/// The model is read from the models folder. Only with --download, which the
/// app adds after the user has agreed, is a missing one fetched. The output
/// folder or file appears when it is complete. What is in the one for notes
/// says PitchModel.activity.
///
/// Standard output has one JSON object per line: "downloading" and
/// "separating" or "listening" with a "fraction", then "finished", or
/// "failed" with a "message", or "unreadable" if macOS cannot read the audio
/// file. A cancelled job just ends. It is cancelled by
/// SIGTERM, and when the program that started it has gone.
@main
struct Service {
    static func main() async {
        let job = Task {
            let options = try Options(CommandLine.arguments.dropFirst())
            if let model = options.model { try await separate(options, model) } else { try await hear(options) }
        }
        let sources = cancelOnTermination(job)
        defer { sources.forEach { $0.cancel() } }
        do {
            try await job.value
        } catch {
            if job.isCancelled { _exit(2) }
            report(["event": "failed", "message": error.localizedDescription])
            exit(1)
        }
    }

    private static func checkInput(_ options: Options) {
        if (try? AVAudioFile(forReading: options.input)) != nil { return }
        report(["event": "unreadable"])
        _exit(1)
    }

    private static func hear(_ options: Options) async throws {
        checkInput(options)
        let model = try await PitchModel.load(models: options.models, download: options.download) {
            report(["event": "downloading", "fraction": $0])
        }
        report(["event": "listening", "fraction": 0.0])
        let activity = try model.activity(in: options.input) { report(["event": "listening", "fraction": $0]) }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: options.output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try activity.write(to: options.output, options: .atomic)
        report(["event": "finished"])
    }

    private static func separate(_ options: Options, _ model: DemucsModel) async throws {
        checkInput(options)
        let separator = try await Separator.load(
            model: model, cacheDirectory: options.models, download: options.download ? .ifMissing : .never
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
        report(["event": "finished", "stems": result.sources, "seconds": result.statistics.elapsedSeconds, "speed": result.statistics.rtfx])
    }

    private static func cancelOnTermination(_ job: Task<Void, Error>) -> [any DispatchSourceProtocol] {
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

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

private struct Options {
    /// What splits the song; nil to hear its notes.
    let model: DemucsModel?
    let models, output, input: URL
    let download: Bool

    init(_ arguments: ArraySlice<String>) throws {
        var arguments = arguments
        let job = arguments.popFirst()
        guard job == "separate" || job == "notes" else { throw Problem("unknown job") }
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
        let model = values["--model"].flatMap(DemucsModel.init(rawValue:))
        guard (model != nil) == (job == "separate") else { throw Problem("unknown model") }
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
