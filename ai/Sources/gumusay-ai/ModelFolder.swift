// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import CryptoKit
import Foundation

/// A model of several large files. A download that was interrupted goes on
/// where it stopped.
struct ModelFolder {
    private struct File {
        let source, path: String
        let size: Int64
        let digest: String
    }

    private let name: String
    /// The last one is config.json: where it is, the model is complete.
    private let files: [File]

    /// ACE-Step 1.5: its base model, and the models for text and sound that go
    /// with it, 6.7 GB.
    static let music = ModelFolder(name: "ace-step", files: [
        File(source: "ACE-Music/acestep-v15-base/resolve/e432212fec32b8965a14ffa57ae653438d6abd14/model.safetensors", path: "model.safetensors",
             size: 4_787_825_604, digest: "4177f600501a6d4bd81cadaa0abac557ffd15c54e5c8cb52053cdb24a0844d6b"),
        File(source: "mlx-community/ACE-Step-1.5-text-encoder-bf16/resolve/e765a284adc856556bc66b4f58cbec11ef088e3d/model.safetensors", path: "text/model.safetensors",
             size: 1_191_588_280, digest: "599f94bbd28c8dcc626f7dc7040403aa7ea6b8be338997df2599838b355cea79"),
        File(source: "mlx-community/ACE-Step-1.5-text-encoder-bf16/resolve/e765a284adc856556bc66b4f58cbec11ef088e3d/tokenizer.json", path: "text/tokenizer.json",
             size: 11_423_705, digest: "def76fb086971c7867b829c23a26261e38d9d74e02139253b38aeb9df8b4b50a"),
        File(source: "mlx-community/ACE-Step-1.5-text-encoder-bf16/resolve/e765a284adc856556bc66b4f58cbec11ef088e3d/config.json", path: "text/config.json",
             size: 1507, digest: "439d60de5ca61e990665d784190a326de8dc2c0f944ddd1cc80978d4623def96"),
        File(source: "mlx-community/ACE-Step-1.5-vae-fp32/resolve/6c44ae6694bf4611f1bf3f5a495f59ab20b8172a/model.safetensors", path: "vae/model.safetensors",
             size: 674_673_616, digest: "a7483613edbed0f099b407732588a6b2d7b9a0a54ccb2c0f663987e8eb7713af"),
        File(source: "mlx-community/ACE-Step-1.5-vae-fp32/resolve/6c44ae6694bf4611f1bf3f5a495f59ab20b8172a/config.json", path: "vae/config.json",
             size: 668, digest: "4b08b9787a31a4ed7990d4e8437ed522c1f6e853be3e685aa7f94faf1c54ea89"),
        File(source: "mlx-community/ACE-Step-1.5-turbo-bf16/resolve/017ae1ba083087d8ac3770d0b7d9e30fe9fc1081/silence_latent.safetensors", path: "silence_latent.safetensors",
             size: 3_840_120, digest: "fd85271a735db886589b98a864d40af0ef4911e91f732c5efdd76f8a07709000"),
        File(source: "ACE-Music/acestep-v15-base/resolve/e432212fec32b8965a14ffa57ae653438d6abd14/config.json", path: "config.json",
             size: 1940, digest: "9bb4f832f2e5e6c8bf7bddab3c6a6da1b13c01d072efbf0ed3c830536c473359"),
    ])

    /// Qwen3 4B with weights of 4 bits, 2.3 GB, which understands requests.
    static let language = ModelFolder(name: "qwen3-4b", files: [
        File(source: "mlx-community/Qwen3-4B-4bit/resolve/4dcb3d101c2a062e5c1d4bb173588c54ea6c4d25/model.safetensors", path: "model.safetensors",
             size: 2_263_022_529, digest: "e240c0bdc0ebb0681bf0da0f98d9719fd6ebe269a3633f81542c13e81345651d"),
        File(source: "mlx-community/Qwen3-4B-4bit/resolve/4dcb3d101c2a062e5c1d4bb173588c54ea6c4d25/tokenizer.json", path: "tokenizer.json",
             size: 11_422_654, digest: "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4"),
        File(source: "mlx-community/Qwen3-4B-4bit/resolve/4dcb3d101c2a062e5c1d4bb173588c54ea6c4d25/config.json", path: "config.json",
             size: 937, digest: "b5efdcf3b0035a3638e7228dad4d85f5c4a23f156eb7cdb0b44c8366a5d34d9b"),
    ])

    /// Whisper large-v3-turbo, 1.6 GB, which writes down what is sung.
    static let words = ModelFolder(name: "whisper-large-v3-turbo", files: [
        File(source: "mlx-community/whisper-large-v3-turbo/resolve/a4aaeec0636e6fef84abdcbe3544cb2bf7e9f6fb/weights.safetensors", path: "weights.safetensors",
             size: 1_613_977_612, digest: "951ed3fc1203e6a62467abb2144a96ce7eafca8fa77e3704fdb8635ff3e7f8a6"),
        File(source: "openai/whisper-large-v3-turbo/resolve/41f01f3fe87f28c78e2fbf8b568835947dd65ed9/tokenizer.json", path: "tokenizer.json",
             size: 2_710_337, digest: "297b13372ac43916285644fb9687add3cc62ee2a1adb60da3dc25cc94c1871fd"),
        File(source: "openai/whisper-large-v3-turbo/resolve/41f01f3fe87f28c78e2fbf8b568835947dd65ed9/generation_config.json", path: "generation_config.json",
             size: 3772, digest: "cce11bfe3aaa6ae9e072ea2637caaec8795e68d9b67e655a5af16ee509681a4c"),
        File(source: "mlx-community/whisper-large-v3-turbo/resolve/a4aaeec0636e6fef84abdcbe3544cb2bf7e9f6fb/config.json", path: "config.json",
             size: 268, digest: "b34fc29e4e11e0a25e812775dd67f4dd16fc2c8eb43d28ae25ff7d660ecb6379"),
    ])

    /// Where the model is, in the folder for all models.
    func folder(models: URL, download: Bool, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let folder = models.appending(path: name), manager = FileManager.default
        let missing = files.filter { !manager.fileExists(atPath: folder.appending(path: $0.path).path) }
        if missing.isEmpty { return folder }
        guard download else { throw Problem("the model is not there") }

        let total = files.reduce(0) { $0 + $1.size }
        var done = total - missing.reduce(0) { $0 + $1.size }
        for file in missing {
            let place = folder.appending(path: file.path), partial = place.appendingPathExtension("part")
            try manager.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            let before = done
            try await Download(from: URL(string: "https://huggingface.co/" + file.source)!, to: partial, size: file.size) {
                progress(Double(before + $0) / Double(total))
            }.run()
            guard try Self.digest(of: partial) == file.digest else {
                try? manager.removeItem(at: partial)
                throw Problem("the downloaded model is damaged")
            }
            try manager.moveItem(at: partial, to: place)
            done += file.size
        }
        return folder
    }

    private static func digest(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try autoreleasepool(invoking: { try handle.read(upToCount: 1 << 24) }), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Fetches a large file. What is there of it already is kept, and a
/// connection that breaks is made again.
private final class Download: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let source, file: URL
    private let size: Int64
    private let progress: @Sendable (Int64) -> Void
    // Used by one connection at a time, on the queue of its session.
    private var handle: FileHandle?
    private var written: Int64 = 0, reported: Int64 = 0
    private var problem: Error?
    private var waiting: CheckedContinuation<Void, Error>?

    init(from source: URL, to file: URL, size: Int64, progress: @escaping @Sendable (Int64) -> Void) {
        self.source = source
        self.file = file
        self.size = size
        self.progress = progress
    }

    func run() async throws {
        var attempts = 0
        while true {
            let before = written
            do {
                return try await connect()
            } catch let error as URLError where error.code != .cancelled {
                try Task.checkCancellation()
                // Only a connection that brought nothing counts.
                attempts = written > before ? 0 : attempts + 1
                if attempts == 5 { throw error }
                try await Task.sleep(for: .seconds(1 << max(1, attempts)))
            }
        }
    }

    private func connect() async throws {
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        written = Int64(try handle.seekToEnd())
        if written == size { return }
        if written > size { try handle.truncate(atOffset: 0); written = 0 }
        self.handle = handle
        problem = nil

        var request = URLRequest(url: source)
        if written > 0 { request.setValue("bytes=\(written)-", forHTTPHeaderField: "Range") }
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiting = $0; task.resume() }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse) async -> URLSession.ResponseDisposition {
        do {
            switch try status(of: response) {
            case 206: break
            case 200: try handle?.truncate(atOffset: 0); written = 0
            default: throw Problem("the server does not have the model")
            }
            return .allow
        } catch {
            problem = error
            return .cancel
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        do {
            try handle?.write(contentsOf: data)
            written += Int64(data.count)
            if written - reported > 8_000_000 { reported = written; progress(written) }
        } catch {
            problem = error
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let waiting = waiting
        self.waiting = nil
        if let error = problem ?? error {
            waiting?.resume(throwing: error)
        } else {
            waiting?.resume(with: written == size ? .success(()) : .failure(URLError(.networkConnectionLost)))
        }
    }
}

/// What a server answers. One that is busy counts as one that cannot be
/// reached now, so that it is asked again.
func status(of response: URLResponse) throws -> Int? {
    let status = (response as? HTTPURLResponse)?.statusCode
    if let status, status == 429 || status >= 500 { throw URLError(.resourceUnavailable) }
    return status
}

/// Tries something again if the network or the server fails, up to five times
/// and after longer and longer waits.
func patiently<Result>(_ body: () async throws -> Result) async throws -> Result {
    for attempt in 1..<5 {
        do {
            return try await body()
        } catch let error as URLError where error.code != .cancelled {
            try await Task.sleep(for: .seconds(1 << attempt))
        }
    }
    return try await body()
}
