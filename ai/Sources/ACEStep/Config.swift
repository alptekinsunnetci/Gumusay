// Copyright (c) 2026 Dustin Nielson (xocialize)
// SPDX-License-Identifier: MIT
//
// From mlx-ace-step-swift, commit fc9e4be2b144ca101b4e013adb9c7a2a918b283a,
// Model/ACEStepConfig.swift; see LICENSES/mlx-ace-step-swift.txt. Changed for Gümüşay:
// only what adding a part to a song needs is left.

import Foundation

/// `AceStepConfig` (acestep/models/common/configuration_acestep_v15.py) as the checkpoint resolves it.
struct ACEStepConfig: Codable, Sendable {
    var hidden_size: Int
    var intermediate_size: Int
    var num_hidden_layers: Int
    var num_attention_heads: Int
    var num_key_value_heads: Int
    var head_dim: Int
    var rms_norm_eps: Double
    var rope_theta: Double
    var max_position_embeddings: Int
    var attention_bias: Bool
    var layer_types: [String]
    var sliding_window: Int
    var use_sliding_window: Bool
    var in_channels: Int
    var audio_acoustic_hidden_dim: Int
    var patch_size: Int
    var text_hidden_dim: Int
    var timbre_hidden_dim: Int
    var timbre_fix_frame: Int
    var pool_window_size: Int
    var fsq_dim: Int
    var fsq_input_levels: [Int]
    var fsq_input_num_quantizers: Int
    var num_lyric_encoder_hidden_layers: Int
    var num_timbre_encoder_hidden_layers: Int
    var num_attention_pooler_hidden_layers: Int
    var num_audio_decoder_hidden_layers: Int
    var is_turbo: Bool

    func isSliding(layer: Int) -> Bool { use_sliding_window && layer_types[layer] == "sliding_attention" }
}

/// The configuration of Qwen3-Embedding-0.6B (mlx-lm's ModelArgs fields).
struct Qwen3Config: Codable, Sendable {
    var hidden_size: Int
    var num_hidden_layers: Int
    var intermediate_size: Int
    var num_attention_heads: Int
    var num_key_value_heads: Int
    var head_dim: Int
    var rms_norm_eps: Double
    var vocab_size: Int
    var rope_theta: Double
    var max_position_embeddings: Int
    var tie_word_embeddings: Bool
}

/// diffusers `AutoencoderOobleck` config.
struct OobleckConfig: Codable, Sendable {
    var audio_channels: Int
    var channel_multiples: [Int]
    var decoder_channels: Int
    var decoder_input_channels: Int
    var downsampling_ratios: [Int]
    var encoder_hidden_size: Int
    var sampling_rate: Int
    var hop: Int { downsampling_ratios.reduce(1, *) }
}
