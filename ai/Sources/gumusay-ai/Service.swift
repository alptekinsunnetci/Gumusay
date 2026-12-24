// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFAudio
import ACEStep
import DemucsAudio
import DemucsMLX
import Foundation

/// Splits a song into its stems, hears its notes or its words, writes one more part for it,
/// writes a new song, or answers a question about the project, and ends:
///
///   gumusay-ai separate --model <name> --models <folder> --output <folder>
///                       [--download] <audio file>
///   gumusay-ai notes --models <folder> --output <file> [--download] <audio file>
///   gumusay-ai words --models <folder> --output <file> [--language <code>]
///                    [--download] <audio file>
///   gumusay-ai part --instrument <name> --description <text> --seed <number>
///                   [--tempo <number>] [--beats <number>] [--key <key>]
///                   [--from <seconds>] [--length <seconds>]
///                   [--part <audio file> --new-from <seconds> --new-length <seconds>]
///                   --models <folder> --output <file> [--download] <audio file>
///   gumusay-ai song --description <text> [--lyrics <text> --language <code>]
///                   --length <seconds> --seed <number>
///                   [--tempo <number>] [--beats <number>] [--key <key>]
///                   --models <folder> --output <file> [--download]
///   gumusay-ai answer --models <folder> --output <file> [--download] <question file>
///
/// The question file is JSON: "questions", each with a "prompt", the whole text
/// for the language model, and "forms", the only ones that the answer can have
/// (Forms). The output has the "answers".
///
/// The output for words is JSON: the "language", which is found out if it is
/// not given, and "lines", each with its words: "text", "start", "end" and
/// "sure", from 0 to 1.
///
/// With --part, that part is played again, with something new in the given
/// passage. All times are those of the song.
///
/// The model is read from the models folder. Only with --download, which the
/// app adds after the user has agreed, is a missing one fetched. The output
/// folder or file appears when it is complete. What is in the one for notes
/// says PitchModel.activity.
///
/// Standard output has one JSON object per line: "downloading" and
/// "separating", "listening", "playing" or "thinking" with a "fraction", then "finished", or
/// "failed" with a "message", or "unreadable" if macOS cannot read the audio
/// file. A cancelled job just ends. It is cancelled by
/// SIGTERM, and when the program that started it has gone.
@main
struct Service {
    static func main() async {
        let job = Task {
            let options = try Options(CommandLine.arguments.dropFirst())
            switch options.job {
            case .separate(let model): try await separate(options, model)
            case .notes: try await hear(options)
            case .words(let language): try await write(options, language)
            case .part(let request), .song(let request): try await play(options, request)
            case .answer: try await answer(options)
            }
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

    /// The audio file, if macOS can read it.
    private static func input(of options: Options) throws -> URL {
        guard let input = options.input else { throw Problem("an audio file is needed") }
        if (try? AVAudioFile(forReading: input)) != nil { return input }
        report(["event": "unreadable"])
        _exit(1)
    }

    private static func hear(_ options: Options) async throws {
        let input = try input(of: options)
        let model = try await PitchModel.load(models: options.models, download: options.download) {
            report(["event": "downloading", "fraction": $0])
        }
        report(["event": "listening", "fraction": 0.0])
        let activity = try model.activity(in: input) { report(["event": "listening", "fraction": $0]) }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: options.output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try activity.write(to: options.output, options: .atomic)
        report(["event": "finished"])
    }

    private static func write(_ options: Options, _ language: String?) async throws {
        struct Heard: Encodable { let language: String, lines: [[HeardWord]] }
        let input = try input(of: options)
        let folder = try await ModelFolder.words.folder(models: options.models, download: options.download) {
            report(["event": "downloading", "fraction": $0])
        }
        report(["event": "listening", "fraction": 0.0])
        let samples = try Sound.mono(input, rate: Double(Whisper.rate))
        let (found, lines) = try Whisper(folder: folder).listen(to: samples, language: language) {
            try Task.checkCancellation()
            report(["event": "listening", "fraction": $0])
        }
        try FileManager.default.createDirectory(at: options.output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Heard(language: found, lines: lines)).write(to: options.output, options: .atomic)
        report(["event": "finished"])
    }

    private static func answer(_ options: Options) async throws {
        struct Question: Decodable { let prompt: String, forms: [String] }
        guard let input = options.input else { throw Problem("a question is needed") }
        let questions = try JSONDecoder().decode([String: [Question]].self, from: Data(contentsOf: input))["questions"] ?? []
        let folder = try await ModelFolder.language.folder(models: options.models, download: options.download) {
            report(["event": "downloading", "fraction": $0])
        }
        report(["event": "thinking", "fraction": 0.0])
        let model = try LanguageModel(folder: folder)
        var answers: [String] = []
        for question in questions {
            answers.append(try model.answer(question.prompt, forms: Forms(question.forms)) { try Task.checkCancellation() })
            report(["event": "thinking", "fraction": Double(answers.count) / Double(questions.count)])
        }
        try FileManager.default.createDirectory(at: options.output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(["answers": answers]).write(to: options.output, options: .atomic)
        report(["event": "finished"])
    }

    private static func play(_ options: Options, _ request: Accompaniment.Request) async throws {
        let input = options.input == nil ? nil : try input(of: options)
        let folder = try await ModelFolder.music.folder(models: options.models, download: options.download) {
            report(["event": "downloading", "fraction": $0])
        }
        report(["event": "playing", "fraction": 0.0])
        // In full the largest model takes 3 GB, and the app and everything else
        // need their share too.
        let bits = options.bits ?? (ProcessInfo.processInfo.physicalMemory < 15 << 30 ? 8 : 16)
        var model = Accompaniment(folder: folder, bits: bits < 16 ? bits : nil)
        let rate = Double(Accompaniment.rate)
        model.heardTakes = { report(["event": "chosen", "fits": $0.map { ($0 * 100).rounded() / 100 }]) }
        let progress: (Double) throws -> Void = {
            try Task.checkCancellation()
            report(["event": "playing", "fraction": $0])
        }
        guard let input else {
            return try finish(options, with: try model.compose(request, length: Int((options.length ?? 60) * rate), progress: progress))
        }
        let song = options.piece(of: try Sound.stereo(input, rate: rate), rate: rate)
        let rewriting = try options.old.map { old in
            let first = max(0, Int((old.from - options.from) * rate)), last = min(song.count / 2, Int((old.from + old.length - options.from) * rate))
            guard first < last else { throw Problem("the passage is somewhere else") }
            return Accompaniment.Rewriting(part: options.piece(of: try Sound.stereo(old.part, rate: rate), rate: rate), passage: first..<last)
        }
        try finish(options, with: try model.play(request, with: song, rewriting: rewriting, progress: progress))
    }

    private static func finish(_ options: Options, with sound: [Float]) throws {
        let partial = options.output.deletingLastPathComponent().appending(path: ".partial-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: partial) }
        try FileManager.default.createDirectory(at: options.output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Sound.write(sound, rate: Double(Accompaniment.rate), to: partial)
        try Task.checkCancellation()
        try? FileManager.default.removeItem(at: options.output)
        try FileManager.default.moveItem(at: partial, to: options.output)
        report(["event": "finished"])
    }

    private static func separate(_ options: Options, _ model: DemucsModel) async throws {
        let input = try input(of: options)
        let separator = try await Separator.load(
            model: model, cacheDirectory: options.models, download: options.download ? .ifMissing : .never
        ) { report(["event": "downloading", "fraction": $0.fractionCompleted]) }
        report(["event": "separating", "fraction": 0.0])
        let result = try await DemucsAudio.separate(input, using: separator) {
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
    enum Job {
        case separate(DemucsModel), notes, words(String?), answer, part(Accompaniment.Request), song(Accompaniment.Request)
    }

    let job: Job
    /// How exact the model for parts is; what suits the Mac if nil.
    var bits: Int?
    /// The part of the song that is wanted, in seconds.
    var from = 0.0, length: Double?
    /// A part that is there already, and its passage that is to be new.
    var old: (part: URL, from: Double, length: Double)?
    let models, output: URL
    /// An audio file or the questions; nil for a new song.
    let input: URL?
    let download: Bool

    init(_ arguments: ArraySlice<String>) throws {
        var arguments = arguments
        let name = arguments.popFirst()
        var values: [String: String] = [:]
        var download = false
        var files: [String] = []
        while let argument = arguments.popFirst() {
            switch argument {
            case "--download": download = true
            case "--model", "--models", "--output", "--instrument", "--description", "--seed", "--tempo", "--beats", "--key", "--from", "--length", "--part", "--new-from", "--new-length", "--lyrics", "--language",
                 "--takes", "--steps", "--shift", "--bits": values[argument] = arguments.popFirst()
            default: files.append(argument)
            }
        }
        switch name {
        case "separate":
            guard let model = values["--model"].flatMap(DemucsModel.init(rawValue:)) else { throw Problem("unknown model") }
            job = .separate(model)
        case "notes": job = .notes
        case "words": job = .words(values["--language"])
        case "answer": job = .answer
        case "part", "song":
            let wish: Accompaniment.Request.Wish
            let lyrics = values["--lyrics"] ?? "", language = values["--language"] ?? "unknown"
            if name == "song" {
                wish = .song(lyrics: lyrics, language: language)
            } else {
                guard let instrument = values["--instrument"], Accompaniment.instruments.contains(instrument) else { throw Problem("unknown instrument") }
                wish = .part(instrument, lyrics: lyrics, language: language)
            }
            guard let seed = values["--seed"].flatMap(UInt64.init) else { throw Problem("--seed is needed") }
            var request = Accompaniment.Request(wish, description: values["--description"] ?? "", seed: seed)
            request.tempo = values["--tempo"].flatMap(Int.init)
            request.beats = values["--beats"].flatMap(Int.init)
            request.key = values["--key"]
            // What plays no notes fits every song equally well, and a good
            // melody has other notes than the chords.
            let playsChords = name == "part" && !["drums", "percussion", "fx", "vocals", "backing_vocals"].contains(values["--instrument"])
            request.takes = min(16, max(1, values["--takes"].flatMap(Int.init) ?? (playsChords ? 4 : 1)))
            if let steps = values["--steps"].flatMap(Int.init), steps > 0 { request.steps = steps }
            if let shift = values["--shift"].flatMap(Float.init), shift > 0 { request.shift = shift }
            from = max(0, values["--from"].flatMap(Double.init) ?? 0)
            length = values["--length"].flatMap(Double.init)
            bits = values["--bits"].flatMap(Int.init)
            if let part = values["--part"] {
                guard let from = values["--new-from"].flatMap(Double.init), let length = values["--new-length"].flatMap(Double.init) else {
                    throw Problem("--new-from and --new-length are needed")
                }
                old = (URL(filePath: part), from, length)
            }
            job = name == "song" ? .song(request) : .part(request)
        default: throw Problem("unknown job")
        }
        guard let models = values["--models"], let output = values["--output"], files.count == (name == "song" ? 0 : 1) else {
            throw Problem("--models, --output and, except for a new song, one file are needed")
        }
        self.models = URL(filePath: models)
        self.output = URL(filePath: output)
        input = files.first.map { URL(filePath: $0) }
        self.download = download
    }

    /// Of samples with two channels in turn; after the end of the song it is
    /// silent.
    func piece(of song: [Float], rate: Double) -> [Float] {
        let first = min(Int(from * rate) * 2, song.count)
        let count = length.map { Int(($0 * rate).rounded()) * 2 } ?? song.count - first
        let piece = song[first..<min(first + count, song.count)]
        return piece + [Float](repeating: 0, count: count - piece.count)
    }
}
