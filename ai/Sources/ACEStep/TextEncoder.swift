// Copyright (c) 2026 Dustin Nielson (xocialize)
// SPDX-License-Identifier: MIT
//
// From mlx-ace-step-swift, commit fc9e4be2b144ca101b4e013adb9c7a2a918b283a,
// Model/Qwen3.swift; see LICENSES/mlx-ace-step-swift.txt. Changed for
// Gümüşay: only what encoding a text needs is left,
// and what it has read can be kept, for writing (LanguageModel.swift).

import MLX
import MLXFast
import MLXNN

/// What a layer remembers of the tokens that it has read.
final class Qwen3Memory {
    private var keys, values: MLXArray?
    /// The tokens; setting it to less forgets the last ones.
    var count = 0

    func add(_ k: MLXArray, _ v: MLXArray) -> (keys: MLXArray, values: MLXArray) {
        let end = count + k.dim(2), room = keys?.dim(2) ?? 0
        if end > room {
            // Room for some more, so that not every token copies all.
            var shape = k.shape
            shape[2] = (end + 511) / 512 * 512 - room
            keys = keys.map { concatenated([$0, MLXArray.zeros(shape, dtype: k.dtype)], axis: 2) } ?? MLXArray.zeros(shape, dtype: k.dtype)
            values = values.map { concatenated([$0, MLXArray.zeros(shape, dtype: v.dtype)], axis: 2) } ?? MLXArray.zeros(shape, dtype: v.dtype)
        }
        keys![0..., 0..., count..<end, 0...] = k
        values![0..., 0..., count..<end, 0...] = v
        count = end
        return (keys![0..., 0..., 0..<end, 0...], values![0..., 0..., 0..<end, 0...])
    }
}

final class Qwen3Attention: Module {
    let heads: Int, kvHeads: Int, headDim: Int, theta: Float
    @ModuleInfo(key: "q_proj") var qProj: Linear
    @ModuleInfo(key: "k_proj") var kProj: Linear
    @ModuleInfo(key: "v_proj") var vProj: Linear
    @ModuleInfo(key: "o_proj") var oProj: Linear
    @ModuleInfo(key: "q_norm") var qNorm: RMSNorm
    @ModuleInfo(key: "k_norm") var kNorm: RMSNorm

    init(_ c: Qwen3Config) {
        heads = c.num_attention_heads; kvHeads = c.num_key_value_heads; headDim = c.head_dim
        theta = Float(c.rope_theta)
        _qProj.wrappedValue = Linear(c.hidden_size, heads * headDim, bias: false)
        _kProj.wrappedValue = Linear(c.hidden_size, kvHeads * headDim, bias: false)
        _vProj.wrappedValue = Linear(c.hidden_size, kvHeads * headDim, bias: false)
        _oProj.wrappedValue = Linear(heads * headDim, c.hidden_size, bias: false)
        _qNorm.wrappedValue = RMSNorm(dimensions: headDim, eps: Float(c.rms_norm_eps))
        _kNorm.wrappedValue = RMSNorm(dimensions: headDim, eps: Float(c.rms_norm_eps))
    }

    func callAsFunction(_ x: MLXArray, _ memory: Qwen3Memory? = nil) -> MLXArray {
        let (b, t) = (x.dim(0), x.dim(1)), offset = memory?.count ?? 0
        var q = qNorm(qProj(x).reshaped(b, t, heads, headDim)).transposed(0, 2, 1, 3)
        var k = kNorm(kProj(x).reshaped(b, t, kvHeads, headDim)).transposed(0, 2, 1, 3)
        var v = vProj(x).reshaped(b, t, kvHeads, headDim).transposed(0, 2, 1, 3)
        q = MLXFast.RoPE(q, dimensions: headDim, traditional: false, base: theta, scale: 1, offset: offset)
        k = MLXFast.RoPE(k, dimensions: headDim, traditional: false, base: theta, scale: 1, offset: offset)
        if let memory { (k, v) = memory.add(k, v) }
        let o = MLXFast.scaledDotProductAttention(queries: q, keys: k, values: v, scale: 1 / Float(headDim).squareRoot(), mask: t == 1 ? .none : .causal)
        return oProj(o.transposed(0, 2, 1, 3).reshaped(b, t, -1))
    }
}

final class Qwen3MLP: Module {
    @ModuleInfo(key: "gate_proj") var gateProj: Linear
    @ModuleInfo(key: "up_proj") var upProj: Linear
    @ModuleInfo(key: "down_proj") var downProj: Linear
    init(_ c: Qwen3Config) {
        _gateProj.wrappedValue = Linear(c.hidden_size, c.intermediate_size, bias: false)
        _upProj.wrappedValue = Linear(c.hidden_size, c.intermediate_size, bias: false)
        _downProj.wrappedValue = Linear(c.intermediate_size, c.hidden_size, bias: false)
    }
    func callAsFunction(_ x: MLXArray) -> MLXArray { downProj(silu(gateProj(x)) * upProj(x)) }
}

final class Qwen3Block: Module {
    @ModuleInfo(key: "self_attn") var selfAttn: Qwen3Attention
    @ModuleInfo(key: "mlp") var mlp: Qwen3MLP
    @ModuleInfo(key: "input_layernorm") var inputLayernorm: RMSNorm
    @ModuleInfo(key: "post_attention_layernorm") var postAttentionLayernorm: RMSNorm
    init(_ c: Qwen3Config) {
        _selfAttn.wrappedValue = Qwen3Attention(c)
        _mlp.wrappedValue = Qwen3MLP(c)
        _inputLayernorm.wrappedValue = RMSNorm(dimensions: c.hidden_size, eps: Float(c.rms_norm_eps))
        _postAttentionLayernorm.wrappedValue = RMSNorm(dimensions: c.hidden_size, eps: Float(c.rms_norm_eps))
    }
    func callAsFunction(_ x: MLXArray, _ memory: Qwen3Memory? = nil) -> MLXArray {
        let h = x + selfAttn(inputLayernorm(x), memory)
        return h + mlp(postAttentionLayernorm(h))
    }
}

/// Qwen3. Of Qwen3-Embedding-0.6B the last hidden states are what the model for music
/// reads of a description; of the lyrics it reads the bare embeddings.
final class Qwen3Model: Module {
    @ModuleInfo(key: "embed_tokens") var embedTokens: Embedding
    @ModuleInfo(key: "layers") var layers: [Qwen3Block]
    @ModuleInfo(key: "norm") var norm: RMSNorm
    init(_ c: Qwen3Config) {
        _embedTokens.wrappedValue = Embedding(embeddingCount: c.vocab_size, dimensions: c.hidden_size)
        _layers.wrappedValue = (0 ..< c.num_hidden_layers).map { _ in Qwen3Block(c) }
        _norm.wrappedValue = RMSNorm(dimensions: c.hidden_size, eps: Float(c.rms_norm_eps))
    }
    /// Hidden states `[1, L, D]` of the tokens, which come after those that
    /// the layers remember.
    func callAsFunction(_ ids: [Int], _ memory: [Qwen3Memory]? = nil) -> MLXArray {
        var x = embeddings(ids)
        for (index, layer) in layers.enumerated() { x = layer(x, memory?[index]) }
        return norm(x)
    }
    func embeddings(_ ids: [Int]) -> MLXArray { embedTokens(MLXArray(ids.map { Int32($0) }).reshaped(1, -1)) }
}
