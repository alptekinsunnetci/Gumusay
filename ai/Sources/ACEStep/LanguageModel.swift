// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import MLX
import MLXNN

/// Qwen3 with weights of 4 bits, which answers with one of the forms that it
/// may use. The same question always gets the same answer.
public final class LanguageModel {
    private let model: Qwen3Model
    private let words: BPETokenizer
    private let memory: [Qwen3Memory]
    /// The tokens that the memory is of.
    private var known: [Int] = []

    public init(folder: URL) throws {
        Memory.cacheLimit = 1 << 28
        words = try BPETokenizer(directory: folder)
        let configuration = try Weights.configuration(Qwen3Config.self, in: folder)
        model = Qwen3Model(configuration)
        memory = (0..<configuration.num_hidden_layers).map { _ in Qwen3Memory() }
        // Only its shape; the weights that come next have that already.
        quantize(model: model, groupSize: 64, bits: 4, filter: { $1 is Linear || $1 is Embedding })
        let weights = try Weights.read(folder.appending(path: "model.safetensors"), under: ["model."])
        try Weights.apply(Dictionary(uniqueKeysWithValues: weights.map { (String($0.key.dropFirst("model.".count)), $0.value) }), to: model)
        Weights.load(model)
    }

    /// `check` is asked before every token and throws to stop it. An answer
    /// that does not end is cut off.
    public func answer(_ prompt: String, forms: Forms, longest: Int = 500, check: () throws -> Void) throws -> String {
        let tokens = words.encode(prompt, addSpecialTokens: false)
        guard !tokens.isEmpty else { throw MusicError("there is no question") }
        // What it has in common with the one before is not read again.
        let common = min(zip(known, tokens).prefix { $0 == $1 }.count, tokens.count - 1)
        for layer in memory { layer.count = common }
        known = Array(tokens.prefix(common))
        var next = Array(tokens[common...]), state = forms.start, answer: [UInt8] = []
        for _ in 0..<longest {
            try check()
            let (token, after) = try best(read(next), forms, state)
            state = after
            answer += words.bytes[token] ?? []
            if forms.isComplete(state) { break }
            next = [token]
        }
        return String(decoding: answer, as: UTF8.self)
    }

    /// How well each token would go on after these.
    private func read(_ tokens: [Int]) -> MLXArray {
        let states = model(tokens, memory)
        known += tokens
        return model.embedTokens.asLinear(states[0..., (states.dim(1) - 1)..., 0...]).reshaped(-1).asType(.float32)
    }

    /// The best of the tokens that the forms allow there.
    private func best(_ scores: MLXArray, _ forms: Forms, _ state: Forms.State) throws -> (Int, Forms.State) {
        func after(_ token: Int) -> Forms.State? {
            guard words.bytes.indices.contains(token), let bytes = words.bytes[token], !bytes.isEmpty else { return nil }
            return forms.after(bytes, from: state)
        }
        let first = argMax(scores).item(Int.self)
        if let next = after(first) { return (first, next) }
        let all = scores.asArray(Float.self)
        for token in all.indices.sorted(by: { all[$0] > all[$1] }) {
            if let next = after(token) { return (token, next) }
        }
        throw MusicError("the model wrote nothing")
    }
}
