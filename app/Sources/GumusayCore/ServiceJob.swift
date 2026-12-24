// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What the AI service reports while it works.
public enum ServiceProgress: Equatable, Sendable {
    case downloading(Double)
    case working(Double)
}

public enum ServiceError: LocalizedError, Equatable {
    case failed(String)
    /// macOS cannot read the format of the file.
    case unreadable
    /// The process ended without a result, for example out of memory.
    case crashed(Int)

    public var errorDescription: String? {
        switch self {
        case .failed(let message): L("Yapay zekâ işi tamamlayamadı: %@", message)
        case .unreadable: L("Yapay zekâ bu dosya biçimini açamıyor. Dosyayı WAV veya M4A biçimine çevirip yeniden deneyin.")
        case .crashed(let status): L("Yapay zekâ süreci beklenmedik biçimde kapandı (%ld). Projeniz etkilenmedi.", status)
        }
    }
}

/// One run of the AI service (ai/), in a process of its own: whatever happens
/// there, the project and the playback go on.
public final class ServiceJob: @unchecked Sendable {
    enum Message: Equatable {
        case progress(ServiceProgress)
        case finished
        case failed(ServiceError)

        /// Reads a line of the service; nil for lines that are not for the app.
        init?(line: String) {
            struct Fields: Decodable {
                let event: String
                let fraction: Double?
                let message: String?
            }
            guard let fields = try? JSONDecoder().decode(Fields.self, from: Data(line.utf8)) else { return nil }
            switch fields.event {
            case "downloading": self = .progress(.downloading(fields.fraction ?? 0))
            case "separating", "listening", "playing", "thinking": self = .progress(.working(fields.fraction ?? 0))
            case "finished": self = .finished
            case "failed": self = .failed(.failed(fields.message ?? ""))
            case "unreadable": self = .failed(.unreadable)
            default: return nil
            }
        }
    }

    public static let service = Bundle.main.bundleURL
        .appending(path: "Contents/Helpers/GumusayAI.app/Contents/MacOS/gumusay-ai")

    private let process = Process()

    private init(_ arguments: [String], store: StemStore, output: URL, download: Bool, _ song: URL?, service: URL) {
        process.executableURL = service
        process.arguments = arguments + ["--models", store.models.path, "--output", output.path] + (download ? ["--download"] : []) + (song.map { [$0.path] } ?? [])
        process.standardInput = FileHandle.nullDevice
    }

    /// Splits a song into stems, in the folder `output`. `download` says that
    /// the user has agreed to download the model.
    public convenience init(song: URL, model: StemModel, store: StemStore, output: URL, download: Bool, service: URL = ServiceJob.service) {
        self.init(["separate", "--model", model.rawValue], store: store, output: output, download: download, song, service: service)
    }

    /// Hears the notes in a song. The file `output` is for `PitchActivity`.
    public convenience init(notesOf song: URL, store: StemStore, output: URL, download: Bool, service: URL = ServiceJob.service) {
        self.init(["notes"], store: store, output: output, download: download, song, service: service)
    }

    /// Writes down what is sung. The file `output` is for `HeardLyrics`; the
    /// language is found out if it is nil.
    public convenience init(wordsOf song: URL, language: String?, store: StemStore, output: URL, download: Bool, service: URL = ServiceJob.service) {
        self.init(["words"] + (language.map { ["--language", $0] } ?? []), store: store, output: output, download: download, song, service: service)
    }

    /// Writes a part for a song, as long as the request says. The file `output`
    /// is a WAV file. With `old`, a file as long as the song, it is that part
    /// with something new in the passage of the request.
    public convenience init(part: PartRequest, for song: URL, old: URL? = nil, store: StemStore, output: URL, download: Bool, service: URL = ServiceJob.service) {
        self.init(part.arguments + (old.map { ["--part", $0.path] } ?? []), store: store, output: output, download: download, song, service: service)
    }

    /// Writes a new song into the WAV file `output`.
    public convenience init(song wish: SongWish, store: StemStore, output: URL, download: Bool, service: URL = ServiceJob.service) {
        self.init(wish.arguments, store: store, output: output, download: download, nil, service: service)
    }

    /// Lets the language model answer the question in a file, as the file
    /// `output` says for `Assistant.answers(in:)`.
    public convenience init(question: URL, store: StemStore, output: URL, download: Bool, service: URL = ServiceJob.service) {
        self.init(["answer"], store: store, output: output, download: download, question, service: service)
    }

    /// Returns when the output is there. Cancelling the task
    /// ends the process.
    public func run(_ report: @escaping @Sendable (ServiceProgress) -> Void) async throws {
        let output = Pipe()
        process.standardOutput = output
        let exits = AsyncStream<Int32> { stream in
            process.terminationHandler = { stream.yield($0.terminationStatus); stream.finish() }
        }
        try Task.checkCancellation()
        try process.run()
        var result: Message?
        try await withTaskCancellationHandler {
            for try await line in output.fileHandleForReading.bytes.lines {
                switch Message(line: line) {
                case .progress(let progress): report(progress)
                case let message?: result = message
                case nil: break
                }
            }
        } onCancel: {
            process.terminate()
        }
        var status: Int32 = 0
        for await exit in exits { status = exit }
        try Task.checkCancellation()
        switch result {
        case .finished where status == 0: return
        case .failed(let error): throw error
        default: throw ServiceError.crashed(Int(status))
        }
    }
}
