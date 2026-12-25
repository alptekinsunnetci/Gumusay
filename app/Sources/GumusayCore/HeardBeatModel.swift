// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What tells a kick, a snare and hi-hats that somebody sings, says or taps
/// from each other, and from a breath or the end of a sound. The networks were
/// trained for this app with the Amateur Vocal Percussion Dataset of Alejandro
/// Delgado (zenodo.org/records/5036529, CC BY 4.0), 9777 sounds of 28 people,
/// and with 35 recordings of drummers from the Groove MIDI Dataset of Google
/// (magenta.tensorflow.org/datasets/groove, CC BY 4.0).
enum HeardBeatModel {
    /// Two layers. What comes in needs no other preparation.
    struct Network {
        let first, firstBias, second, secondBias: [Float]

        /// The logarithms of how likely each of the answers is.
        func callAsFunction(_ input: [Float]) -> [Double] {
            func layer(_ input: [Float], _ weights: [Float], _ bias: [Float]) -> [Float] {
                bias.indices.map { row in
                    var sum = bias[row]
                    for (place, value) in input.enumerated() { sum += value * weights[row * input.count + place] }
                    return sum
                }
            }
            let last = layer(layer(input, first, firstBias).map { max(0, $0) }, second, secondBias).map(Double.init)
            let most = last.max() ?? 0, sum = log(last.reduce(0) { $0 + exp($1 - most) }) + most
            return last.map { $0 - sum }
        }
    }

    /// Whether what was found is no hit or one.
    static let isHit = Network(
        first: numbers(0.000149190311, """
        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\
        Z/8aAlj7Ift7AeYC1RIGHt3betp2/gsH
        """),
        firstBias: numbers(0.000188713699, """
        AYCb6mcIZ/7eODgHuPcnlY0vWPgxLmzw
        """),
        second: numbers(3.02091251e-05, """
        By4ECqkNSamTtaFOAx52cYpHAbb0rXTmO9Vos8q0SxfaQ6PAAYCix7exEB58MAc/
        """),
        secondBias: numbers(8.16104488e-07, """
        /38BgA==
        """))

    /// Kick, snare, closed and open hi-hat.
    static let drum = Network(
        first: numbers(3.65855611e-05, """
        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
        """),
        firstBias: numbers(0.000123270416, """
        AbD967z2SvzmR/fvTx58yf9/854k1Ec/NtudCy3LR5s=
        """),
        second: numbers(3.3301554e-05, """
        JUC9zzN6U9ByCwz07v28TXECyLJmSwQaY/0WstubAYBH635MRPpb9ylSXd+RwNcin/WgBz6pEz1i5qIx4q3KDWS9HNWy4xROj9Ne1og2Y/bM0IfHAjtT3JZG/Oh1JvjxlUAFszraZtmqys9z1xpGt49SMVKL1u6z\
        ur3PUBIcviU=
        """),
        secondBias: numbers(2.66083381e-05, """
        IjxVx/9/0JY=
        """))

    private static func numbers(_ scale: Double, _ text: String) -> [Float] {
        let bytes = [UInt8](Data(base64Encoded: text) ?? Data())
        return stride(from: 0, to: bytes.count - 1, by: 2).map { Float(Double(Int16(bitPattern: UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8)) * scale) }
    }
}
