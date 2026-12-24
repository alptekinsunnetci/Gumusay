// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import CoreML
import CryptoKit
import Foundation

/// Basic Pitch by Spotify, which hears the notes in a recording. How a song
/// is cut into windows is as in its basic_pitch/inference.py.
struct PitchModel {
    private static let source = "https://raw.githubusercontent.com/spotify/basic-pitch/fa5997af0a8210982619003269994a1be25eddf3/basic_pitch/saved_models/icassp_2022/nmp.mlpackage/"
    /// With their SHA-256.
    private static let files = [
        ("Manifest.json", "c1fa5ef8acc34703edcd4e90e9a8640bd4673d9f3a68753c3b9d1ca0365e2928"),
        ("Data/com.apple.CoreML/model.mlmodel", "af7bf7d49bc167e0bf0c30aa2ca6b432c3e10df048d2dd4173ff3a738c020858"),
        ("Data/com.apple.CoreML/weights/weight.bin", "691a6b63c7ddcdde0ee131ff3986dcb1250df47cd738612efde966ba9b4c99cd"),
    ]
    private static let rate = 22050.0, window = 43844, hop = 256, keys = 88
    /// Of the 172 frames for a window 15 at each end are not used.
    private static let edge = 15, frames = 172

    private let model: MLModel

    /// Reads the model from <models>/basic-pitch, or first puts it there.
    static func load(models: URL, download: Bool, progress: (Double) -> Void) async throws -> PitchModel {
        let folder = models.appending(path: "basic-pitch"), package = folder.appending(path: "nmp.mlpackage")
        if !FileManager.default.fileExists(atPath: package.appending(path: "Manifest.json").path) {
            guard download else { throw Problem("the model is not there") }
            try await fetch(into: folder, as: package, progress: progress)
        }
        let compiled = try await MLModel.compileModel(at: package)
        defer { try? FileManager.default.removeItem(at: compiled) }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly // as Basic Pitch does; it is fast enough
        return PitchModel(model: try MLModel(contentsOf: compiled, configuration: configuration))
    }

    private static func fetch(into folder: URL, as package: URL, progress: (Double) -> Void) async throws {
        let manager = FileManager.default
        let partial = folder.appending(path: ".partial-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: partial) }
        for (index, (path, digest)) in files.enumerated() {
            progress(Double(index) / Double(files.count))
            let data = try await patiently {
                let (data, response) = try await URLSession.shared.data(from: URL(string: source + path)!)
                guard try status(of: response) == 200 else { throw Problem("the server does not have the model") }
                return data
            }
            guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == digest else { throw Problem("the downloaded model is damaged") }
            let file = partial.appending(path: path)
            try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        // All at once, so that there is never half a model.
        try? manager.removeItem(at: package)
        try manager.moveItem(at: partial, to: package)
    }

    /// For each frame of 256 samples and each of 88 keys how likely it is that
    /// a note sounds, and after all of those, that one begins.
    func activity(in song: URL, progress: (Double) -> Void) throws -> Data {
        let samples = try Sound.mono(song, rate: Self.rate)
        let step = Self.window - 2 * Self.edge * Self.hop
        let used = Self.frames - 2 * Self.edge
        let input = try MLMultiArray(shape: [1, NSNumber(value: Self.window), 1], dataType: .float32)
        var sounds: [Float] = [], begins: [Float] = []
        // The first window begins with silence where its edge is.
        var start = -Self.edge * Self.hop
        while start < samples.count {
            try Task.checkCancellation()
            input.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, _ in
                for index in 0..<Self.window { buffer[index] = samples.indices.contains(start + index) ? samples[start + index] : 0 }
            }
            let result = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input_2": input]))
            func part(_ name: String) throws -> ArraySlice<Float> {
                guard let array = result.featureValue(for: name)?.multiArrayValue, array.count == Self.frames * Self.keys else {
                    throw Problem("the model is a different one")
                }
                return MLShapedArray<Float>(converting: array).scalars[Self.edge * Self.keys..<(Self.edge + used) * Self.keys]
            }
            sounds += try part("Identity_1")
            begins += try part("Identity_2")
            start += step
            progress(min(1, Double(start) / Double(max(1, samples.count))))
        }
        let wanted = min(sounds.count, samples.count * used / step * Self.keys)
        return [sounds, begins].reduce(into: Data()) { data, half in
            half.prefix(wanted).withUnsafeBytes { data.append(contentsOf: $0) }
        }
    }
}
