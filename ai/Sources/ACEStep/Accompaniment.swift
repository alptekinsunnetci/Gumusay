// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import MLX
import MLXNN
import MLXRandom

/// Plays along with a song: ACE-Step 1.5 hears the song and writes one more
/// part for it ("lego" in ACE-Step's own words, which only its base model
/// can do). It also writes whole songs, from nothing but words. How the model is asked follows acestep/core/generation/handler
/// and models/base/modeling_acestep_v15_base.py of
/// https://github.com/ace-step/ACE-Step-1.5, commit 2e59c9d (MIT; see
/// LICENSES/ace-step.txt).
public struct Accompaniment {
    public struct Request: Sendable {
        public enum Wish: Sendable {
            /// One more part of a song that is heard. What plays it has one
            /// of the names the model has learned. A voice has lyrics.
            case part(String, lyrics: String, language: String)
            /// A new song. Without lyrics nobody sings. The language is a
            /// code such as "en".
            case song(lyrics: String, language: String)
        }

        public var wish: Wish
        /// How it sounds, best in English.
        public var description: String
        public var tempo: Int?
        /// Beats in a bar.
        public var beats: Int?
        /// Such as "A minor".
        public var key: String?
        public var seed: UInt64
        /// So many begin, and the one whose notes fit the song best goes on.
        public var takes = 1
        public var steps = 30
        public var guidance: Float = 7
        /// More than 1 spends more steps on the beginning, where the notes
        /// are decided, and fewer on the sound.
        public var shift: Float = 3

        public init(_ wish: Wish, description: String, seed: UInt64) {
            self.wish = wish
            self.description = description
            self.seed = seed
        }
    }

    /// A part that is there already, of which one passage is to be new.
    public struct Rewriting: Sendable {
        /// Two channels in turn at 48 kHz, as long as the song.
        let part: [Float]
        /// The passage, in samples of one channel.
        let passage: Range<Int>

        public init(part: [Float], passage: Range<Int>) {
            self.part = part
            self.passage = passage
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
    /// Steps on each side of a new passage in which the old part turns into
    /// it, and those after them in which the sound does.
    private static let blend = 12, fade = 3
    /// Where the old part is silent for at least so many steps, which is four
    /// seconds, it says nothing about the new passage.
    private static let pause = 100
    /// After so many steps it can be heard which notes a take will play. As
    /// it was then, up to so many pieces of it are listened to.
    private static let audition = 8, pieces = 6

    private let folder: URL
    private let bits: Int?
    /// Gets how well each take fits, from -1 to 1.
    public var heardTakes: (([Double]) -> Void)?

    /// The models are in `folder`, as ModelFolder puts them there. With `bits`
    /// (4 or 8) the largest one needs less memory.
    public init(folder: URL, bits: Int?) {
        self.folder = folder
        self.bits = bits
    }

    /// A new song with so many samples in each of two channels, which come in
    /// turn, at 48 kHz.
    public func compose(_ request: Request, length: Int, progress: (Double) throws -> Void) throws -> [Float] {
        let frames = max(Self.shortest, (length + Self.hop - 1) / Self.hop), playing = 0.92
        Memory.cacheLimit = 1 << 29
        let silence = try self.silence()
        let conditions = try read(request, seconds: length / Self.rate, silence: silence)
        Memory.clearCache()
        // There is nothing to hear.
        let context = silence[..<frames].expandedDimensions(axis: 0).asType(.float32)
        guard context.dim(1) == frames else { throw MusicError("the song is too long") }
        let latents = try write(request, conditions: conditions, context: context, old: nil, choose: nil) { try progress(playing * $0) }
        Memory.clearCache()
        let song = try sound(latents) { try progress(playing + (1 - playing) * $0) }.prefix(2 * length)
        let peak = song.reduce(0) { max($0, abs($1)) }
        return song.map { $0 * 0.9 / max(peak, 0.001) }
    }

    private func silence() throws -> MLXArray {
        let silence = try loadArrays(url: folder.appending(path: "silence_latent.safetensors"))["silence_latent"]
        guard let silence else { throw MusicError("the model is a different one") }
        return silence
    }

    /// The new part for `song`, both with two channels in turn at 48 kHz and
    /// equally long. One model after the other is in memory. With
    /// `rewriting` it is the old part with a new passage that fits what is
    /// before and after it; a little further away nothing is changed.
    public func play(_ request: Request, with song: [Float], rewriting: Rewriting? = nil, progress: (Double) throws -> Void) throws -> [Float] {
        let length = song.count / 2
        let frames = max(Self.shortest, (length + Self.hop - 1) / Self.hop)
        Memory.cacheLimit = 1 << 29
        // How far along it is after hearing the song, and before the sound.
        let (hearing, playing) = (0.04, 0.92)

        let silence = try self.silence()
        let context = try hear(song, frames: frames, silence: silence) { try progress(hearing * $0 / (rewriting == nil ? 1 : 2)) }
        Memory.clearCache()
        let old = try rewriting.map { rewriting in
            let steps = rewriting.passage.lowerBound / Self.hop..<(rewriting.passage.upperBound + Self.hop - 1) / Self.hop
            return Old(latents: try hear(rewriting.part, frames: frames, silence: silence) { try progress(hearing * (1 + $0) / 2) },
                       passage: steps, kept: Self.kept(rewriting.part, frames: frames, outside: steps))
        }
        Memory.clearCache()
        let conditions = try read(request, seconds: length / Self.rate, silence: silence)
        Memory.clearCache()
        var choose: (([MLXArray]) throws -> Int)?
        let passage = old?.passage.clamped(to: 0..<length / Self.hop) ?? 0..<length / Self.hop
        if request.takes > 1, passage.count * Self.hop >= Fit.piece {
            choose = { try self.best(of: $0, for: song, in: passage) }
        }
        let latents = try write(request, conditions: conditions, context: context, old: old, choose: choose) { try progress(hearing + (playing - hearing) * $0) }
        Memory.clearCache()
        let part = try sound(latents) { try progress(playing + (1 - playing) * $0) }
        let new = Array(part.prefix(2 * length))
        guard let rewriting, let old else { return Self.level(new, with: song) }
        return Self.join(rewriting.part, old.kept.contains(true) ? Self.level(new, like: old, of: rewriting.part) : Self.level(new, with: song),
                         around: old.passage)
    }

    /// A new passage is to be hardly louder than what is around it, however
    /// loud the model likes to play. From the old sound to the passage the
    /// level changes little by little.
    private static func level(_ new: [Float], like old: Old, of part: [Float]) -> [Float] {
        var around: Float = 0, count = 0
        for (frame, kept) in old.kept.enumerated() where kept {
            for value in part[min(part.count, frame * hop * 2)..<min(part.count, (frame + 1) * hop * 2)] { (around, count) = (around + value * value, count + 1) }
        }
        let passage = new[min(new.count, old.passage.lowerBound * hop * 2)..<min(new.count, old.passage.upperBound * hop * 2)]
        guard count > 0, !passage.isEmpty else { return new }
        let wanted = 1.2 * (around / Float(count)).squareRoot()
        let own = (passage.reduce(0) { $0 + $1 * $1 } / Float(passage.count)).squareRoot(), peak = passage.reduce(0) { max($0, abs($1)) }
        let gain = min(1, wanted / max(own, 0.001), 0.9 / max(peak, 0.001))
        let (first, last, length) = (old.passage.lowerBound * hop, old.passage.upperBound * hop, Float(blend * hop))
        return new.enumerated().map { index, value in
            let distance = Float(max(first - index / 2, index / 2 - last, 0)) / length
            return value * (gain + (1 - gain) * min(1, distance))
        }
    }

    /// The model likes to play louder than full scale. The part is to be no
    /// louder than the song it joins.
    private static func level(_ part: [Float], with song: [Float]) -> [Float] {
        func loudness(_ sound: [Float]) -> Float { (sound.reduce(0) { $0 + $1 * $1 } / Float(max(1, sound.count))).squareRoot() }
        let peak = part.reduce(0) { max($0, abs($1)) }, own = loudness(part), wanted = loudness(song)
        let gain = min(1, 0.9 / max(peak, 0.001), wanted > 0.001 ? wanted / max(own, 0.001) : 1)
        return part.map { $0 * gain }
    }

    /// Which of the takes fits the song best, judged by a few pieces of the
    /// passage where the song has notes.
    private func best(of takes: [MLXArray], for song: [Float], in passage: Range<Int>) throws -> Int {
        let fit = Fit(), size = Fit.piece / Self.hop
        let sung = fit.shares(Array(song[min(song.count, passage.lowerBound * Self.hop * 2)...]))
        let heard = sung.indices.filter { sung[$0] != nil && ($0 + 1) * size <= passage.count }
        guard !heard.isEmpty else { return 0 }
        let count = min(Self.pieces, heard.count)
        let chosen = (0..<count).map { heard[$0 * heard.count / count] }
        let coder = try self.coder(part: "decoder.")
        let fits = takes.map { take in
            let played = chosen.map { piece in
                let start = passage.lowerBound + piece * size
                let sound = coder.decode(take[0..., start..<start + size, 0...]).asType(.float32).asArray(Float.self)
                Memory.clearCache()
                return fit.shares(sound).first ?? nil
            }
            return Fit.compare(played, with: chosen.map { sung[$0] })
        }
        heardTakes?(fits)
        return fits.indices.max { fits[$0] < fits[$1] } ?? 0
    }

    // MARK: Rewriting

    private struct Old {
        /// The old part as the model hears it.
        let latents: MLXArray
        /// The steps that are to be new.
        let passage: Range<Int>
        /// For each step whether the model is to go by the old part.
        let kept: [Bool]
    }

    private static func kept(_ part: [Float], frames: Int, outside passage: Range<Int>) -> [Bool] {
        var kept = (0..<frames).map { frame in
            let samples = part[min(part.count, frame * hop * 2)..<min(part.count, (frame + 1) * hop * 2)]
            return samples.contains { abs($0) > 0.000_01 }
        }
        // Short rests belong to the part.
        var start = 0
        while start < frames {
            let end = kept[start...].firstIndex { $0 != kept[start] } ?? frames
            if !kept[start], end - start < pause { for frame in start..<end { kept[frame] = true } }
            start = end
        }
        for frame in passage.clamped(to: 0..<frames) { kept[frame] = false }
        return kept
    }

    /// The new sound in the passage and the old one elsewhere.
    private static func join(_ old: [Float], _ new: [Float], around passage: Range<Int>) -> [Float] {
        let first = (passage.lowerBound - blend) * hop, last = (passage.upperBound + blend) * hop, length = Float(fade * hop)
        return zip(old, new).enumerated().map { index, samples in
            let time = index / 2
            let distance = Float(max(first - time, time - last, 0)) / length
            return distance >= 1 ? samples.0 : samples.1 + (samples.0 - samples.1) * distance
        }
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
        let instruction: String, sung: (String, String)
        switch request.wish {
        case .part(let instrument, let words, let code):
            (instruction, sung) = ("Generate the \(instrument.uppercased()) track based on the audio context:", (words, code))
        case .song(let words, let code):
            (instruction, sung) = ("Fill the audio semantic mask based on the given conditions:", (words, code))
        }
        let (lyrics, language) = sung.0.isEmpty ? ("[Instrumental]", "unknown") : sung
        let about = """
            # Instruction
            \(instruction)

            # Caption
            \(request.description)

            # Metas
            - bpm: \(request.tempo.map(String.init) ?? "N/A")
            - timesignature: \(request.beats.map(String.init) ?? "N/A")
            - keyscale: \(request.key ?? "N/A")
            - duration: \(seconds) seconds
            <|endoftext|>

            """
        let reader = Qwen3Model(try Weights.configuration(Qwen3Config.self, in: files))
        let weights = try Weights.read(files.appending(path: "model.safetensors"))
        try Weights.apply(Dictionary(uniqueKeysWithValues: weights.map { (String($0.key.dropFirst("model.".count)), $0.value) }), to: reader)
        let text = reader(words.encode(about, maxLength: 256))
        let singing = reader.embeddings(words.encode("# Languages\n\(language)\n\n# Lyric\n\(lyrics)<|endoftext|>", maxLength: 2048))
        eval(text, singing)

        let configuration = try Weights.configuration(ACEStepConfig.self, in: folder)
        let encoder = AceStepConditionEncoder(configuration)
        try Weights.apply(try part("encoder."), to: encoder)
        // No recording says how it is to sound, so silence is the example.
        let example = silence[..<configuration.timbre_fix_frame].expandedDimensions(axis: 0).asType(.bfloat16)
        let ones = { (array: MLXArray) in MLXArray.ones([1, array.dim(1)], dtype: .int32) }
        let (conditions, _) = encoder(text: text, textKeep: ones(text), lyrics: singing, lyricKeep: ones(singing), references: example, referenceOrder: [0])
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

    /// With an old part, what the model goes by is set back to it during the
    /// first half of the steps, and mixed with it at the end. That is how
    /// ACE-Step rewrites (handler/repaint_step_injection.py), only that here
    /// the model hears the song meanwhile, and not the old part alone.
    private func write(_ request: Request, conditions: MLXArray, context: MLXArray, old: Old?, choose: (([MLXArray]) throws -> Int)?,
                       progress: (Double) throws -> Void) throws -> MLXArray {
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
        let kept = old.map { MLXArray($0.kept, [1, context.dim(1), 1]) }
        /// One take in the making.
        struct Take {
            let noise: MLXArray
            var state: MLXArray
            var guide: Guide
            /// What it will sound like as far as the model knows by now.
            var guess: MLXArray?
        }
        var takes = (0..<max(1, choose == nil ? 1 : request.takes)).map { index in
            let noise = MLXRandom.normal(context.shape, key: MLXRandom.key(request.seed &+ UInt64(index) &* 1_000_003))
            return Take(noise: noise, state: noise, guide: Guide(strength: request.guidance))
        }
        let audition = min(Self.audition, request.steps - 1), all = Double((takes.count - 1) * audition + request.steps)
        var done = 0.0
        for (step, (now, next)) in zip(times, times.dropFirst()).enumerated() {
            for index in takes.indices {
                try progress(done / all)
                var take = takes[index]
                let time = MLXArray([now, now]), both = concatenated([take.state, take.state], axis: 0).asType(.bfloat16)
                let velocity = model(both, timestep: time, timestepR: time, contextLatents: surroundings, cache: cache).asType(.float32)
                let change = take.guide(wanted: velocity[..<1], unasked: velocity[1...])
                take.guess = takes.count > 1 && step + 1 == audition ? take.state - change * now : nil
                take.state = take.state - change * (now - next)
                if let old, let kept, step < request.steps / 2 {
                    take.state = which(kept, next * take.noise + (1 - next) * old.latents, take.state)
                }
                eval([take.state, take.guide.memory] + (take.guess.map { [$0] } ?? []))
                takes[index] = take
                done += 1
            }
            if let choose, step + 1 == audition, takes.count > 1 {
                takes = [takes[try choose(takes.compactMap(\.guess))]]
                Memory.clearCache()
            }
        }
        var state = takes[0].state
        if let old {
            let share = old.kept.indices.map { frame in
                let distance = max(old.passage.lowerBound - frame, frame - old.passage.upperBound + 1, 0)
                return max(0, 1 - Float(distance) / Float(Self.blend + 1))
            }
            let new = MLXArray(share, [1, share.count, 1])
            state = new * state + (1 - new) * old.latents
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
