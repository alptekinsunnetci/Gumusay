// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What the AI service reports while it splits a song.
public enum StemProgress: Equatable, Sendable {
    case downloading(Double)
    case separating(Double)
}

public enum StemError: LocalizedError, Equatable {
    case failed(String)
    /// macOS cannot read the format of the file.
    case unreadable
    /// The process ended without a result, for example out of memory.
    case crashed(Int)

    public var errorDescription: String? {
        switch self {
        case .failed(let message): L("Ayrıştırılamadı: %@", message)
        case .unreadable: L("Bu dosya biçimi stem'lere ayrılamıyor. Dosyayı WAV veya M4A biçimine çevirip yeniden deneyin.")
        case .crashed(let status): L("Ayrıştırma süreci beklenmedik biçimde kapandı (%ld). Projeniz etkilenmedi.", status)
        }
    }
}

/// One run of the AI service (ai/), in a process of its own: whatever happens
/// there, the project and the playback go on.
public final class StemJob: @unchecked Sendable {
    enum Message: Equatable {
        case progress(StemProgress)
        case finished
        case failed(StemError)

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
            case "separating": self = .progress(.separating(fields.fraction ?? 0))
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

    /// `download` says that the user has agreed to download the model.
    public init(song: URL, model: StemModel, store: StemStore, output: URL, download: Bool, service: URL = StemJob.service) {
        process.executableURL = service
        process.arguments = ["separate", "--model", model.rawValue, "--models", store.models.path, "--output", output.path]
            + (download ? ["--download"] : []) + [song.path]
        process.standardInput = FileHandle.nullDevice
    }

    /// Returns when the stems are in the output folder. Cancelling the task
    /// ends the process.
    public func run(_ report: @escaping @Sendable (StemProgress) -> Void) async throws {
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
        default: throw StemError.crashed(Int(status))
        }
    }
}
