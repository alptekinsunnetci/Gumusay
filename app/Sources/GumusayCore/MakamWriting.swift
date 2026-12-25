// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The notes of a makam on a staff, with the signs of Arel, Ezgi and Uzdilek:
/// they raise or lower a note by 1, 4, 5 or 8 commas.
struct MakamWriting {
    /// Their names in MusicXML, as scores of Turkish music use them.
    static let signs = [-8: "double-slash-flat", -5: "flat", -4: "slash-flat", -1: "quarter-flat", 0: "natural", 1: "quarter-sharp", 4: "sharp", 5: "slash-quarter-sharp", 8: "slash-sharp"]
    /// And back, where "flat" is the ordinary sign.
    static func commas(_ sign: String) -> Int? { signs.first { $0.value == sign }?.key }
    /// From C to B, above G, in commas and in semitones above C.
    private static let letters = [22, 31, 40, 44, 0, 9, 18], semitones = [0, 2, 4, 5, 7, 9, 11]

    let signature: [(step: Int, commas: Int)]
    /// How each of the twelve notes is written, beginning with C.
    private let notes: [(step: Int, commas: Int)]

    /// In semitones, as MusicXML has it.
    static func alter(_ commas: Int) -> String { String(format: "%.3g", Double(commas) * 12 / 53) }

    init(_ makam: Makam) {
        signature = makam.signature.split(separator: " ").map { (WrittenPitch.steps.firstIndex(of: String($0.prefix(1)))!, Int($0.dropFirst())!) }
        // Where its notes are, above G.
        let karar = [7: 0, 9: 9, 11: 17][makam.written] ?? 0
        var places: [Int: Double] = [:]
        for commas in makam.commas {
            let note = (makam.written + Int(((Double(commas) * Makam.comma + makam.lift) / 100).rounded())) % 12
            places[note] = Double(karar + commas)
        }
        /// The ways to write one, all as near to it as signs can be.
        func ways(_ place: Double) -> [(step: Int, commas: Int)] {
            var ways: [(step: Int, commas: Int)] = [], best = Double.infinity
            for step in Self.letters.indices {
                for sign in [0, -1, 1, 4, -4, 5, -5] {
                    let away = abs((place - Double(Self.letters[step] + sign)).truncatingRemainder(dividingBy: 53)), miss = min(away, 53 - away)
                    if miss < best - 0.01 { (ways, best) = ([], miss) }
                    if miss < best + 0.01 { ways.append((step, sign)) }
                }
            }
            return ways.sorted { abs($0.commas) < abs($1.commas) }
        }
        // Those without a sign have their letter. Then each of the others takes
        // one that is free, those with the smallest signs first, and if there is
        // none, the nearest.
        var left = places.mapValues(ways), taken: Set<Int> = []
        var notes: [(step: Int, commas: Int)] = [(0, 0), (0, 4), (1, 0), (2, -5), (2, 0), (3, 0), (3, 4), (4, 0), (4, 4), (5, 0), (6, -5), (6, 0)]
        for (note, ways) in left where ways[0].commas == 0 {
            notes[note] = ways[0]
            taken.insert(ways[0].step)
            left[note] = nil
        }
        while let (note, way) = left.compactMap({ note, ways in ways.first { !taken.contains($0.step) }.map { (note, $0) } }).min(by: { (abs($0.1.commas), $0.0) < (abs($1.1.commas), $1.0) }) {
            notes[note] = way
            taken.insert(way.step)
            left[note] = nil
        }
        for (note, ways) in left { notes[note] = ways[0] }
        self.notes = notes
    }

    /// What the signature says about a letter.
    func usual(_ step: Int) -> Int { signature.first { $0.step == step }?.commas ?? 0 }

    func written(_ pitch: Int) -> WrittenPitch {
        let note = notes[(pitch % 12 + 12) % 12]
        let octave = ((Double(pitch - Self.semitones[note.step]) - Double(note.commas) * 12 / 53) / 12).rounded()
        return WrittenPitch(step: note.step, alter: note.commas, octave: Int(octave) - 1)
    }
}
