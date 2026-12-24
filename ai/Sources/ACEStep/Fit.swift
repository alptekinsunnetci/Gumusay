// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import MLX

/// How well the notes of a part fit those of the song. Both are looked at in
/// short pieces: which of the twelve notes sound how much? A part that plays
/// the chords of the song has about the same ones.
struct Fit {
    /// In samples of one channel, at the rate of Accompaniment.
    static let piece = 2 * Accompaniment.rate
    /// Lows that no instrument plays and highs that are only overtones.
    private static let lowest = 38.0, highest = 2000.0

    private let window: MLXArray
    /// For each frequency how much it counts for each note.
    private let notes: MLXArray

    init() {
        let count = Self.piece
        window = MLXArray((0..<count).map { Float(0.5 - 0.5 * cos(2 * .pi * Double($0) / Double(count))) })
        var weights = [Float](repeating: 0, count: (count / 2 + 1) * 12)
        for index in 1...count / 2 {
            let frequency = Double(index) * Double(Accompaniment.rate) / Double(count)
            guard frequency > Self.lowest, frequency < Self.highest else { continue }
            let note = Int((12 * log2(frequency / 440) + 69).rounded()) % 12
            weights[index * 12 + note] = Float(1 / frequency)
        }
        notes = MLXArray(weights, [count / 2 + 1, 12])
    }

    /// The share of the twelve notes in each piece of `sound`, which has two
    /// channels in turn. nil where nothing sounds.
    func shares(_ sound: [Float]) -> [[Float]?] {
        let count = sound.count / 2 / Self.piece
        guard count > 0 else { return [] }
        let both = MLXArray(Array(sound[..<(count * Self.piece * 2)]), [count, Self.piece, 2])
        let spectrum = abs(MLXFFT.rfft(both.mean(axis: 2) * window, axis: 1)).square()
        let shares = matmul(spectrum, notes).asArray(Float.self)
        return (0..<count).map { piece in
            let values = Array(shares[piece * 12..<(piece + 1) * 12]), sum = values.reduce(0, +)
            // About -70 dB.
            return sum > 1 ? values.map { $0 / sum } : nil
        }
    }

    /// From -1 to 1; what plays nothing where the song plays does not fit.
    static func compare(_ part: [[Float]?], with song: [[Float]?]) -> Double {
        let all = zip(part, song).compactMap { part, song in song.map { song in part.map { alike($0, song) } ?? -1 } }
        return all.isEmpty ? 0 : all.reduce(0, +) / Double(all.count)
    }

    private static func alike(_ a: [Float], _ b: [Float]) -> Double {
        let first = a.map { Double($0) - 1.0 / 12 }, second = b.map { Double($0) - 1.0 / 12 }
        let size = { (values: [Double]) in values.reduce(0) { $0 + $1 * $1 }.squareRoot() }
        let sizes = size(first) * size(second)
        return sizes > 1e-9 ? zip(first, second).reduce(0) { $0 + $1.0 * $1.1 } / sizes : 0
    }
}
