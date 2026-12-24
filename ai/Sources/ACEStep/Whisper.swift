// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only
//
// The network is that of OpenAI's Whisper (Copyright (c) 2022 OpenAI), after
// whisper.py and audio.py of mlx-whisper (Copyright (c) 2023 Apple Inc.), both
// MIT; see LICENSES/whisper.txt.

import Foundation
import MLX
import MLXFast
import MLXNN

struct WhisperConfig: Decodable {
    let n_mels, n_audio_ctx, n_audio_state, n_audio_head, n_audio_layer: Int
    let n_vocab, n_text_ctx, n_text_state, n_text_head, n_text_layer: Int
}

private final class WhisperAttention: Module {
    let heads: Int
    let query, key, value, out: Linear

    init(_ size: Int, heads: Int) {
        self.heads = heads
        query = Linear(size, size)
        key = Linear(size, size, bias: false)
        value = Linear(size, size)
        out = Linear(size, size)
    }

    private func split(_ x: MLXArray) -> MLXArray { x.reshaped(x.dim(0), x.dim(1), heads, -1).transposed(0, 2, 1, 3) }

    func keysAndValues(_ x: MLXArray) -> (keys: MLXArray, values: MLXArray) { (split(key(x)), split(value(x))) }

    /// To itself, and to what `memory` has of the tokens before.
    func callAsFunction(_ x: MLXArray, _ memory: Qwen3Memory? = nil) -> MLXArray {
        var known = keysAndValues(x)
        if let memory { known = memory.add(known.keys, known.values) }
        return attend(x, known, mask: memory == nil || x.dim(1) == 1 ? .none : .causal)
    }

    func attend(_ x: MLXArray, _ known: (keys: MLXArray, values: MLXArray), mask: MLXFast.ScaledDotProductAttentionMaskMode = .none) -> MLXArray {
        let asked = split(query(x))
        let answer = MLXFast.scaledDotProductAttention(queries: asked, keys: known.keys, values: known.values, scale: 1 / Float(asked.dim(3)).squareRoot(), mask: mask)
        return out(answer.transposed(0, 2, 1, 3).reshaped(x.shape))
    }

    /// Where one head looks, before it is made to add up to 1.
    func look(_ x: MLXArray, _ known: (keys: MLXArray, values: MLXArray), head: Int) -> MLXArray {
        let asked = split(query(x))[0, head].asType(.float32), keys = known.keys[0, head].asType(.float32)
        return matmul(asked, keys.transposed()) / Float(asked.dim(1)).squareRoot()
    }
}

private final class WhisperBlock: Module {
    let attn: WhisperAttention
    @ModuleInfo(key: "attn_ln") var attnNorm: LayerNorm
    @ModuleInfo(key: "cross_attn") var cross: WhisperAttention?
    @ModuleInfo(key: "cross_attn_ln") var crossNorm: LayerNorm?
    let mlp1, mlp2: Linear
    @ModuleInfo(key: "mlp_ln") var mlpNorm: LayerNorm

    init(_ size: Int, heads: Int, listens: Bool) {
        attn = WhisperAttention(size, heads: heads)
        _attnNorm.wrappedValue = LayerNorm(dimensions: size)
        _cross.wrappedValue = listens ? WhisperAttention(size, heads: heads) : nil
        _crossNorm.wrappedValue = listens ? LayerNorm(dimensions: size) : nil
        mlp1 = Linear(size, 4 * size)
        mlp2 = Linear(4 * size, size)
        _mlpNorm.wrappedValue = LayerNorm(dimensions: size)
    }

    func callAsFunction(_ x: MLXArray, memory: Qwen3Memory? = nil, heard: (keys: MLXArray, values: MLXArray)? = nil, look: ((WhisperAttention, MLXArray) -> Void)? = nil) -> MLXArray {
        var x = x + attn(attnNorm(x), memory)
        if let cross, let crossNorm, let heard {
            let asking = crossNorm(x)
            look?(cross, asking)
            x = x + cross.attend(asking, heard)
        }
        return x + mlp2(gelu(mlp1(mlpNorm(x))))
    }
}

private final class WhisperEncoder: Module {
    let conv1, conv2: Conv1d
    let blocks: [WhisperBlock]
    @ModuleInfo(key: "ln_post") var norm: LayerNorm

    init(_ c: WhisperConfig) {
        conv1 = Conv1d(inputChannels: c.n_mels, outputChannels: c.n_audio_state, kernelSize: 3, padding: 1)
        conv2 = Conv1d(inputChannels: c.n_audio_state, outputChannels: c.n_audio_state, kernelSize: 3, stride: 2, padding: 1)
        blocks = (0..<c.n_audio_layer).map { _ in WhisperBlock(c.n_audio_state, heads: c.n_audio_head, listens: false) }
        _norm.wrappedValue = LayerNorm(dimensions: c.n_audio_state)
    }

    func callAsFunction(_ sound: MLXArray, places: MLXArray) -> MLXArray {
        var x = gelu(conv2(gelu(conv1(sound)))) + places
        for block in blocks { x = block(x) }
        return norm(x)
    }
}

private final class WhisperDecoder: Module {
    @ModuleInfo(key: "token_embedding") var embedding: Embedding
    @ParameterInfo(key: "positional_embedding") var places: MLXArray
    let blocks: [WhisperBlock]
    let ln: LayerNorm

    init(_ c: WhisperConfig) {
        _embedding.wrappedValue = Embedding(embeddingCount: c.n_vocab, dimensions: c.n_text_state)
        _places.wrappedValue = MLXArray.zeros([c.n_text_ctx, c.n_text_state])
        blocks = (0..<c.n_text_layer).map { _ in WhisperBlock(c.n_text_state, heads: c.n_text_head, listens: true) }
        ln = LayerNorm(dimensions: c.n_text_state)
    }
}

private final class WhisperNetwork: Module {
    let encoder: WhisperEncoder
    let decoder: WhisperDecoder

    init(_ c: WhisperConfig) {
        encoder = WhisperEncoder(c)
        decoder = WhisperDecoder(c)
    }
}

/// Whisper large-v3-turbo, which writes down what is sung.
public final class Whisper {
    public static let rate = 16000
    /// 30 seconds, in frames of a hundredth of a second.
    private static let window = 3000, hop = 160, size = 400

    private let network: WhisperNetwork
    private let configuration: WhisperConfig
    private let tokens: WhisperTokens
    private let words: WhisperWords
    private let places: MLXArray

    public init(folder: URL) throws {
        Memory.cacheLimit = 1 << 28
        configuration = try Weights.configuration(WhisperConfig.self, in: folder)
        tokens = try WhisperTokens(Data(contentsOf: folder.appending(path: "generation_config.json")))
        words = WhisperWords(bytes: try BPETokenizer(directory: folder).bytes)
        network = WhisperNetwork(configuration)
        try Weights.apply(Weights.read(folder.appending(path: "weights.safetensors"), under: ["encoder.", "decoder."]), to: network)
        Weights.load(network)
        let (count, half) = (configuration.n_audio_ctx, configuration.n_audio_state / 2)
        let angles = (0..<count).map { place in (0..<half).map { Double(place) * exp(-log(10000) * Double($0) / Double(half - 1)) } }
        places = MLXArray(angles.flatMap { row in row.map { Float(sin($0)) } + row.map { Float(cos($0)) } }, [1, count, 2 * half]).asType(.float16)
    }

    /// The words in a recording with one channel, in lines. The language is a
    /// code such as "tr"; nil finds it out. The same recording always gives
    /// the same words.
    public func listen(to samples: [Float], language: String?, progress: (Double) throws -> Void) throws -> (language: String, lines: [[HeardWord]]) {
        guard samples.contains(where: { abs($0) > 1e-4 }) else { return (language ?? "", []) }
        let sound = spectrogram(samples), frames = samples.count / Self.hop
        let language = try language ?? self.language(of: sound, frames: frames)
        guard let code = tokens.languages[language] else { throw MusicError("Whisper does not know this language") }
        var lines: [[HeardWord]] = [], place = 0, spoken = 0.0
        while place < frames {
            try progress(Double(place) / Double(frames))
            let count = min(Self.window, frames - place), length = Double(count) / 100, offset = Double(place) / 100
            let heard = hear(sound, from: place, count: count)
            let written = try write(heard, code)
            // Nobody sings.
            if written.silent {
                place += count
                continue
            }
            let (found, next, closed) = tokens.lines(written.tokens, length: length)
            var end = next
            if let timed = time(found, heard, code, language: language, frames: count / 2, spoken: spoken - offset) {
                lines += timed.filter { !$0.isEmpty }.map { $0.map { HeardWord(text: $0.text, start: $0.start + offset, end: $0.end + offset, sure: $0.sure) } }
                if let last = timed.last(where: { !$0.isEmpty })?.last?.end, last > 0 {
                    spoken = last + offset
                    if !closed { end = last }
                }
            }
            place += max(100, min(count, Int((end * 100).rounded())))
        }
        try progress(1)
        return (language, lines)
    }

    // MARK: - Sound

    /// 128 bands for each hundredth of a second, with 30 seconds of silence
    /// after the end.
    private func spectrogram(_ samples: [Float]) -> MLXArray {
        let bins = Self.size / 2 + 1, frames = samples.count / Self.hop + Self.window
        let turn = 2 * Double.pi / Double(Self.size)
        func wave(_ function: (Double) -> Double) -> MLXArray {
            var values: [Float] = []
            for sample in 0..<Self.size {
                let shape = 0.5 - 0.5 * cos(turn * Double(sample))
                for bin in 0..<bins { values.append(Float(function(turn * Double(sample * bin % Self.size)) * shape)) }
            }
            return MLXArray(values, [Self.size, bins])
        }
        let (cosine, sine) = (wave(cos), wave(sin))
        let filters = MLXArray(Self.bands(configuration.n_mels), [bins, configuration.n_mels])
        var pieces: [MLXArray] = []
        for first in stride(from: 0, to: frames, by: Self.window) {
            let count = min(Self.window, frames - first)
            var piece = [Float](repeating: 0, count: count * Self.size)
            for frame in 0..<count {
                let start = (first + frame) * Self.hop - Self.size / 2
                for index in 0..<Self.size where abs(start + index) < samples.count { piece[frame * Self.size + index] = samples[abs(start + index)] }
            }
            let cut = MLXArray(piece, [count, Self.size])
            let power = square(matmul(cut, cosine)) + square(matmul(cut, sine))
            let bands = log10(maximum(matmul(power, filters), MLXArray(Float(1e-10))))
            eval(bands)
            pieces.append(bands)
        }
        let all = concatenated(pieces, axis: 0)
        let result = ((maximum(all, all.max() - 8) + 4) / 4).asType(.float16)
        eval(result)
        return result
    }

    /// Bands as wide as an ear hears them, after librosa.filters.mel; for
    /// each of 201 frequencies the share of every band.
    static func bands(_ count: Int) -> [Float] {
        let bins = size / 2 + 1, step = 200.0 / 3, bend = 1000.0, bent = 15.0, growth = log(6.4) / 27
        func mel(_ hertz: Double) -> Double { hertz < bend ? hertz / step : bent + log(hertz / bend) / growth }
        func hertz(_ mel: Double) -> Double { mel < bent ? mel * step : bend * exp(growth * (mel - bent)) }
        let top = mel(Double(rate) / 2), edges = (0..<count + 2).map { hertz(top * Double($0) / Double(count + 1)) }
        return (0..<bins).flatMap { bin in
            let here = Double(bin) * Double(rate) / Double(size)
            return (0..<count).map { band in
                let low = edges[band], middle = edges[band + 1], high = edges[band + 2]
                let share: Double = min((here - low) / (middle - low), (high - here) / (high - middle))
                return Float(max(0, share) * 2 / (high - low))
            }
        }
    }

    /// What the network has heard in a window, for each layer that writes.
    private func hear(_ sound: MLXArray, from place: Int, count: Int) -> [(keys: MLXArray, values: MLXArray)] {
        var piece = sound[place..<place + count]
        // Beyond the end of the song it is as silent as bands of 0 are.
        if count < Self.window { piece = concatenated([piece, MLXArray.zeros([Self.window - count, piece.dim(1)], dtype: .float16)], axis: 0) }
        let heard = network.encoder(piece.expandedDimensions(axis: 0), places: places)
        let known = network.decoder.blocks.map { $0.cross!.keysAndValues(heard) }
        eval(known.flatMap { [$0.keys, $0.values] })
        return known
    }

    // MARK: - Writing

    private func states(_ written: [Int], from place: Int, _ memory: [Qwen3Memory], _ heard: [(keys: MLXArray, values: MLXArray)], look: ((Int, WhisperAttention, MLXArray) -> Void)? = nil) -> MLXArray {
        let decoder = network.decoder
        var x = decoder.embedding(MLXArray(written.map(Int32.init)).reshaped(1, -1)) + decoder.places[place..<place + written.count]
        for (index, block) in decoder.blocks.enumerated() {
            x = block(x, memory: memory[index], heard: heard[index], look: look.map { look in { look(index, $0, $1) } })
        }
        return decoder.ln(x)
    }

    private func scores(_ states: MLXArray) -> MLXArray { network.decoder.embedding.asLinear(states).asType(.float32) }

    private func emptyMemory() -> [Qwen3Memory] { network.decoder.blocks.map { _ in Qwen3Memory() } }

    /// Which language it is, from up to five windows of the song: many begin
    /// without a voice.
    private func language(of sound: MLXArray, frames: Int) throws -> String {
        let count = min(5, max(1, frames / Self.window)), codes = tokens.languages.sorted { $0.value < $1.value }
        var sums = [Double](repeating: 0, count: codes.count)
        for index in 0..<count {
            let place = count == 1 ? 0 : (frames - Self.window) * index / (count - 1)
            let heard = hear(sound, from: place, count: min(Self.window, frames - place))
            let all = softmax(scores(states([tokens.start], from: 0, emptyMemory(), heard)).reshaped(-1)).asArray(Float.self)
            // A window without a voice says little.
            let voice = 1 - Double(all[tokens.noSpeech]), own = codes.map { Double(all[$0.value]) }, sum = max(1e-9, own.reduce(0, +))
            for (language, share) in own.enumerated() { sums[language] += voice * share / sum }
        }
        return codes[sums.indices.max { sums[$0] < sums[$1] }!].key
    }

    private struct Written {
        var tokens: [Int]
        /// The mean of the logarithms of how likely they were.
        var sure: Double
        var silent: Bool
        /// Whether it says the same again and again.
        var repeats: Bool
    }

    private func write(_ heard: [(keys: MLXArray, values: MLXArray)], _ code: Int) throws -> Written {
        var tries: [Written] = []
        for warmth in [0, 0.2, 0.4, 0.6] {
            let written = try write(heard, code, warmth: warmth)
            if written.silent || (!written.repeats && written.sure > -1) { return written }
            tries.append(written)
        }
        // None is good; the likeliest of those that do not repeat themselves.
        let good = tries.filter { !$0.repeats }
        return (good.isEmpty ? tries : good).max { $0.sure < $1.sure }!
    }

    /// With warmth it is not always the likeliest word that is written.
    private func write(_ heard: [(keys: MLXArray, values: MLXArray)], _ code: Int, warmth: Double) throws -> Written {
        let memory = emptyMemory(), first = [tokens.start, code, tokens.transcribe], most = configuration.n_text_ctx / 2
        var chance = Chance(seed: UInt64(warmth * 1000) + 1)
        var written: [Int] = [], sum = 0.0
        let start = scores(states(first, from: 0, memory, heard))
        let silence = Double(softmax(start[0, 0]).asArray(Float.self)[tokens.noSpeech])
        var next = start[0, first.count - 1].asArray(Float.self)
        while written.count < most {
            tokens.restrict(&next, after: written)
            let top = next.max()!, all = next.reduce(0) { $0 + Double(exp($1 - top)) }
            let token = warmth == 0 ? next.firstIndex(of: top)! : chance.pick(next, warmth: warmth)
            sum += Double(next[token] - top) - log(all)
            if token == tokens.end { break }
            written.append(token)
            next = scores(states([token], from: first.count + written.count - 1, memory, heard)).asArray(Float.self)
        }
        let sure = sum / Double(written.count + 1), text = Data(words.text(written.filter { $0 < tokens.end }).utf8)
        // zlib makes a text that repeats itself much smaller.
        let packed = text.isEmpty ? 0 : try (text as NSData).compressed(using: .zlib).length + 6
        return Written(tokens: written, sure: sure, silent: silence > 0.6 && sure < -1, repeats: packed > 0 && Double(text.count) > 2.4 * Double(packed))
    }

    /// Chance that is the same each time.
    private struct Chance {
        var state: UInt64
        init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

        private mutating func number() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var x = state
            x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
            x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((x ^ (x >> 31)) >> 11) / Double(1 << 53)
        }

        mutating func pick(_ scores: [Float], warmth: Double) -> Int {
            let top = Double(scores.max()!), shares = scores.map { exp((Double($0) - top) / warmth) }
            var rest = number() * shares.reduce(0, +)
            for (index, share) in shares.enumerated() where share > 0 {
                rest -= share
                if rest <= 0 { return index }
            }
            return scores.firstIndex(of: Float(top))!
        }
    }

    // MARK: - Times

    /// When each word was sung: where some heads look while they write it.
    private func time(_ lines: [WhisperTokens.Line], _ heard: [(keys: MLXArray, values: MLXArray)], _ code: Int, language: String, frames: Int, spoken: Double) -> [[HeardWord]]? {
        let text = lines.flatMap(\.tokens)
        guard !text.isEmpty, frames > 0 else { return nil }
        let first = [tokens.start, code, tokens.transcribe], all = first + [tokens.noTimes] + text + [tokens.end]
        var looks: [MLXArray] = []
        let last = states(all, from: 0, emptyMemory(), heard) { [tokens] layer, attention, asking in
            for follower in tokens.followers where follower.layer == layer { looks.append(attention.look(asking, heard[layer], head: follower.head)) }
        }
        let shares = softmax(scores(last)[0, first.count..<first.count + text.count, 0..<tokens.end], axis: -1)
        let sure = takeAlong(shares, MLXArray(text.map(Int32.init)).reshaped(-1, 1), axis: 1).reshaped(-1)
        let tables = looks.map { look -> MLXArray in
            let shares = softmax(look[0..., 0..<frames], axis: -1), mean = shares.mean(axis: 0, keepDims: true)
            return (shares - mean) / maximum(sqrt(square(shares - mean).mean(axis: 0, keepDims: true)), MLXArray(Float(1e-12)))
        }
        eval(tables + [sure])
        var cost = [Float](repeating: 0, count: all.count * frames)
        for table in tables {
            for (index, value) in WhisperWords.calmed(table.asArray(Float.self), columns: frames).enumerated() { cost[index] -= value / Float(tables.count) }
        }
        let begins = WhisperWords.path(Array(cost[first.count * frames..<(all.count - 1) * frames]), columns: frames)
        return words.timed(lines, begins: begins, sure: sure.asArray(Float.self), language: language, spoken: spoken)
    }
}
