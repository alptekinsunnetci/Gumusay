// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What tells a kick, a snare and hi-hats that somebody sings, says or taps
/// from each other: a network with one layer of 16. It was trained for this app
/// with the Amateur Vocal Percussion Dataset of Alejandro Delgado
/// (zenodo.org/records/5036529, CC BY 4.0): 9777 sounds of 28 people.
enum HeardBeatModel {
    static let first = numbers(4.35213211e-05, """
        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
        """)

    static let firstBias = numbers(0.000257789662, """
        tfg0Dv9/4QwNGdDunE/9+XgB++M9+JvRMgpOExL8vDU=
        """)

    static let second = numbers(3.6170031e-05, """
        0TxlzOtw8azW4RRm7alBXs4cQtkYWNa1jsD4i4fvPd8TJSlR7fJU7R1VjrMGyFjNxGJvCoGsWiYdJQUlAYBKPQCc983c7JhN2dsN25cquzucqQipQiERORxDWAIBCWPP1gypwEDUpO5O1ocbtTgbye7s505A46fJ\
        RLQ5ToQqjxU=
        """)

    static let secondBias = numbers(2.83554863e-05, """
        AYBoDmZhmeA=
        """)

    private static func numbers(_ scale: Double, _ text: String) -> [Float] {
        let bytes = [UInt8](Data(base64Encoded: text) ?? Data())
        return stride(from: 0, to: bytes.count - 1, by: 2).map { Float(Double(Int16(bitPattern: UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8)) * scale) }
    }
}
