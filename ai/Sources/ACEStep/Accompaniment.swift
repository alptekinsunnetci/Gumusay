// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import MLX
import MLXNN
import MLXRandom

/// Plays along with a song: ACE-Step 1.5 hears the song and writes one more
/// part for it ("lego" in ACE-Step's own words, which only its base model
/// can do). How the model is asked follows acestep/core/generation/handler
/// and models/base/modeling_acestep_v15_base.py of
/// https://github.com/ace-step/ACE-Step-1.5, commit 2e59c9d (MIT; see
/// LICENSES/ace-step.txt).
public struct Accompaniment {
    public struct Request: Sendable {
        /// What plays, by one of the names the model has learned.
        public var instrument: String
        /// How it plays, best in English.
        public var description: String
        public var tempo: Int?
        /// Beats in a bar.
        public var beats: Int?
        /// Such as "A minor".
        public var key: String?
        public var seed: UInt64
        public var steps = 50
        public var guidance: Float = 7
        /// More than 1 spends more steps on the beginning, where the notes
        /// are decided, and fewer on the sound.
        public var shift: Float = 1

        public init(instrument: String, description: String, seed: UInt64) {
            self.instrument = instrument
            self.description = description
            self.seed = seed
        }
    }

    public static let instruments = [
        "drums", "percussion", "bass", "guitar", "keyboard", "synth", "strings", "brass", "woodwinds", "fx", "vocals", "backing_vocals",
    ]
    public static let rate = 48000
    /// Samples for each step of time of the model, and the fewest steps.
    private static let hop = 1920, shortest = 128
    /// Steps that are turned into sound at once, and the additional ones on
    /// each side: more than the 9 which one step can hear.
    private static let window = 224, edge = 16

    private let folder: URL
    private let bits: Int?

    /// The models are in `folder`, as MusicModel puts them there. With `bits`
    /// (4 or 8) the largest one needs less memory.
    public init(folder: URL, bits: Int?) {
        self.folder = folder
        self.bits = bits
    }

    /// The new part for `song`, both with two channels in turn at 48 kHz and
    /// equally long. One model after the other is in memory.
    public func play(_ request: Request, with song: [Float], progress: (Double) throws -> Void) throws -> [Float] {
        let length = song.count / 2
        let frames = max(Self.shortest, (length + Self.hop - 1) / Self.hop)
        Memory.cacheLimit = 1 << 29
        // How far along it is after hearing the song, and before the sound.
        let (hearing, playing) = (0.04, 0.92)

        let silence = try loadArrays(url: folder.appending(path: "silence_latent.safetensors"))["silence_latent"]
        guard let silence else { throw MusicError("the model is a different one") }
        let context = try hear(song, frames: frames, silence: silence) { try progress(hearing * $0) }
        Memory.clearCache()
        let conditions = try read(request, seconds: length / Self.rate, silence: silence)
        Memory.clearCache()
        let latents = try write(request, conditions: conditions, context: context) { try progress(hearing + (playing - hearing) * $0) }
        Memory.clearCache()
        let part = try sound(latents) { try progress(playing + (1 - playing) * $0) }
        return Self.level(Array(part.prefix(2 * length)), with: song)
    }

    /// The model likes to play louder than full scale. The part is to be no
    /// louder than the song it joins.
    private static func level(_ part: [Float], with song: [Float]) -> [Float] {
        func loudness(_ sound: [Float]) -> Float { (sound.reduce(0) { $0 + $1 * $1 } / Float(max(1, sound.count))).squareRoot() }
        let peak = part.reduce(0) { max($0, abs($1)) }, own = loudness(part), wanted = loudness(song)
        let gain = min(1, 0.9 / max(peak, 0.001), wanted > 0.001 ? wanted / max(own, 0.001) : 1)
        return part.map { $0 * gain }
    }

    // MARK: Hearing

    /// The song as the model hears it, `[1, frames, 64]`.
    private func hear(_ song: [Float], frames: Int, silence: MLXArray, progress: (Double) throws -> Void) throws -> MLXArray {
        let coder = try self.coder(part: "encoder.")
        let heard = (song.count / 2 + Self.hop - 1) / Self.hop
        let padded = song + [Float](repeating: 0, count: heard * Self.hop * 2 - song.count)
        let latents = try Self.windows(heard, progress: progress) { range in
            let audio = padded[range.lowerBound * Self.hop * 2..<range.upperBound * Self.hop * 2]
            return coder.encodeMean(MLXArray(Array(audio), [1, range.count * Self.hop, 2]))
        }
        guard heard < frames else { return latents }
        let rest = silence[..<(frames - heard)].expandedDimensions(axis: 0).asType(latents.dtype)
        return concatenated([latents, rest], axis: 1)
    }

    private func sound(_ latents: MLXArray, progress: (Double) throws -> Void) throws -> [Float] {
        let coder = try self.coder(part: "decoder.")
        return try Self.windows(latents.dim(1), unit: Self.hop, progress: progress) { coder.decode(latents[0..., $0, 0...]) }.asArray(Float.self)
    }

    /// Computes something for a long time in windows that overlap, so that
    /// it needs little memory. `unit` is how much comes out for each step.
    private static func windows(_ count: Int, unit: Int = 1, progress: (Double) throws -> Void, _ compute: (Range<Int>) -> MLXArray) throws -> MLXArray {
        var parts: [MLXArray] = []
        for start in stride(from: 0, to: count, by: window) {
            let end = min(count, start + window)
            let wide = max(0, start - edge)..<min(count, end + edge)
            let part = compute(wide)[0..., (start - wide.lowerBound) * unit..<(end - wide.lowerBound) * unit, 0...].asType(.float32)
            eval(part)
            parts.append(part)
            Memory.clearCache()
            try progress(Double(end) / Double(count))
        }
        return concatenated(parts, axis: 1)
    }

    private func coder(part: String) throws -> AutoencoderOobleck {
        let files = folder.appending(path: "vae")
        let coder = AutoencoderOobleck(try Weights.configuration(OobleckConfig.self, in: files))
        try Weights.apply(try Weights.read(files.appending(path: "model.safetensors")), to: coder)
        // Only the half that is used is ever read.
        for (name, array) in coder.parameters().flattened() where name.hasPrefix(part) { eval(array) }
        return coder
    }

    // MARK: Reading

    /// What is wanted, as the model that writes the part takes it.
    private func read(_ request: Request, seconds: Int, silence: MLXArray) throws -> MLXArray {
        let files = folder.appending(path: "text")
        let words = try BPETokenizer(directory: files)
        let about = """
            # Instruction
            Generate the \(request.instrument.uppercased()) track based on the audio context:

            # Caption
            \(request.description)

            # Metas
            - bpm: \(request.tempo.map(String.init) ?? "N/A")
            - timesignature: \(request.beats.map(String.init) ?? "N/A")
            - keyscale: \(request.key ?? "N/A")
            - duration: \(seconds) seconds
            <|endoftext|>

            """
        let lyrics = "# Languages\nunknown\n\n# Lyric\n[Instrumental]<|endoftext|>"
        let reader = Qwen3Model(try Weights.configuration(Qwen3Config.self, in: files))
        let weights = try Weights.read(files.appending(path: "model.safetensors"))
        try Weights.apply(Dictionary(uniqueKeysWithValues: weights.map { (String($0.key.dropFirst("model.".count)), $0.value) }), to: reader)
        let text = reader(words.encode(about, maxLength: 256)), sung = reader.embeddings(words.encode(lyrics, maxLength: 2048))
        eval(text, sung)

        let configuration = try Weights.configuration(ACEStepConfig.self, in: folder)
        let encoder = AceStepConditionEncoder(configuration)
        try Weights.apply(try part("encoder."), to: encoder)
        // No recording says how it is to sound, so silence is the example.
        let example = silence[..<configuration.timbre_fix_frame].expandedDimensions(axis: 0).asType(.bfloat16)
        let ones = { (array: MLXArray) in MLXArray.ones([1, array.dim(1)], dtype: .int32) }
        let (conditions, _) = encoder(text: text, textKeep: ones(text), lyrics: sung, lyricKeep: ones(sung), references: example, referenceOrder: [0])
        eval(conditions)
        return conditions
    }

    /// The weights of one part of the model that writes.
    private func part(_ name: String) throws -> [String: MLXArray] {
        let arrays = try Weights.read(folder.appending(path: "model.safetensors"), under: [name])
        return Dictionary(uniqueKeysWithValues: arrays.map { key, value in
            // The convolutions are stored in the layout of PyTorch.
            switch key {
            case "decoder.proj_in.1.weight": ("proj_in.weight", value.transposed(0, 2, 1))
            case "decoder.proj_in.1.bias": ("proj_in.bias", value)
            case "decoder.proj_out.1.weight": ("proj_out.weight", value.transposed(1, 2, 0))
            case "decoder.proj_out.1.bias": ("proj_out.bias", value)
            default: (String(key.dropFirst(name.count)), value)
            }
        })
    }

    // MARK: Writing

    private func write(_ request: Request, conditions: MLXArray, context: MLXArray, progress: (Double) throws -> Void) throws -> MLXArray {
        let model = AceStepDiTModel(try Weights.configuration(ACEStepConfig.self, in: folder))
        let nothing = try part("null_condition_emb").values.first
        guard let nothing else { throw MusicError("the model is a different one") }
        try Weights.apply(try part("decoder."), to: model, bits: bits) { $0.hasPrefix("layers.") }
        Weights.load(model)

        // At each step the model is asked twice: with what is wanted, and
        // without. The difference is made larger.
        let cache = model.crossCache(concatenated([conditions, broadcast(nothing, to: conditions.shape)], axis: 0))
        eval(cache.layers.flatMap { [$0.0, $0.1] })
        let everywhere = MLXArray.ones(context.shape, dtype: .float32)
        let around = concatenated([context, everywhere], axis: -1).asType(.bfloat16)
        let surroundings = concatenated([around, around], axis: 0)
        eval(surroundings)

        let times = (0...request.steps).map { step in
            let time = 1 - Float(step) / Float(request.steps)
            return request.shift * time / (1 + (request.shift - 1) * time)
        }
        var state = MLXRandom.normal(context.shape, key: MLXRandom.key(request.seed))
        var guide = Guide(strength: request.guidance)
        for (step, (now, next)) in zip(times, times.dropFirst()).enumerated() {
            try progress(Double(step) / Double(request.steps))
            let time = MLXArray([now, now]), both = concatenated([state, state], axis: 0).asType(.bfloat16)
            let velocity = model(both, timestep: time, timestepR: time, contextLatents: surroundings, cache: cache).asType(.float32)
            state = state - guide(wanted: velocity[..<1], unasked: velocity[1...]) * (now - next)
            eval(state, guide.memory)
        }
        guard !isNaN(state).any().item(Bool.self) else { throw MusicError("the model wrote nothing") }
        try progress(1)
        return state
    }
}

/// Adaptive projected guidance as models/common/apg_guidance.py has it. (The
/// version for MLX there lacks the negative momentum.)
struct Guide {
    let strength: Float
    var memory = MLXArray(Float(0))

    mutating func callAsFunction(wanted: MLXArray, unasked: MLXArray) -> MLXArray {
        memory = (wanted - unasked) - 0.75 * memory
        let size = sqrt(memory.square().sum(axis: 1, keepDims: true))
        let change = memory * minimum(MLXArray(Float(1)), 2.5 / maximum(size, 1e-8))
        let direction = wanted / maximum(sqrt(wanted.square().sum(axis: 1, keepDims: true)), 1e-12)
        let sideways = change - (change * direction).sum(axis: 1, keepDims: true) * direction
        return wanted + (strength - 1) * sideways
    }
}
