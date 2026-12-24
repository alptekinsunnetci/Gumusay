// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Which notes were sung in a recording, and how far each moment has to move
/// to be in tune.
public struct PitchCorrection: Equatable, Sendable {
    public struct SungNote: Equatable, Sendable {
        /// Places in `SungPitch.keys`.
        public let span: Range<Int>
        /// The middle of what was sung, as a MIDI key with fractions.
        public let key: Double
        /// Chosen by the user; nil if the scale decides.
        public var chosen: Int?
    }

    public let pitch: SungPitch
    public var notes: [SungNote]
    /// The notes it may be; nil for all twelve.
    public var scale: Key?
    /// If the project has one, it goes to the notes of its makam instead.
    public var intonation: Intonation?
    /// How much of the way to the right note, from 0 to 1.
    public var strength = 1.0
    /// How much of the vibrato and the glides within a note goes, from 0 to 1.
    public var flatness = 0.0
    /// How many semitones higher the clip is heard than its file is.
    public let transposed: Double

    public init(_ pitch: SungPitch, scale: Key?, intonation: Intonation? = nil, transposed: Double = 0) {
        (self.pitch, self.scale, self.intonation, self.transposed) = (pitch, scale, intonation, transposed)
        notes = pitch.stretches.flatMap { Self.notes(in: $0, of: pitch.keys) }
    }

    // MARK: Notes

    /// Divides a stretch where the pitch goes from one note to another: every
    /// new note has to explain the pitch better by more than it costs.
    private static func notes(in stretch: Range<Int>, of all: [Double?]) -> [SungNote] {
        let keys = stretch.map { all[$0] ?? 0 }, shortest = 6, longest = 800, cost = 5.0
        guard keys.count >= shortest else { return [] }
        var sums = [0.0], squares = [0.0]
        // Relative to the first one, so that the squares stay small.
        for key in keys { sums.append(sums.last! + key - keys[0]); squares.append(squares.last! + (key - keys[0]) * (key - keys[0])) }
        var best = [Double](repeating: .infinity, count: keys.count + 1), from = [Int](repeating: 0, count: keys.count + 1)
        best[0] = 0
        for end in shortest...keys.count {
            for start in max(0, end - longest)...(end - shortest) where best[start] < .infinity {
                let count = Double(end - start), sum = sums[end] - sums[start]
                let price = best[start] + max(0, squares[end] - squares[start] - sum * sum / count) + cost
                if price < best[end] { (best[end], from[end]) = (price, start) }
            }
        }
        var notes: [SungNote] = [], end = keys.count
        while end > 0 {
            let start = from[end], sung = keys[start..<end].sorted()
            // What only passes by is no note of its own.
            let slope = abs(keys[end - 1] - keys[start]), passes = end - start < 12 && slope > 1.5
            if !passes { notes.append(SungNote(span: stretch.lowerBound + start..<stretch.lowerBound + end, key: sung[sung.count / 2])) }
            end = start
        }
        return notes.reversed()
    }

    /// In a minor key also the seventh that leads to the first note.
    public static func isAllowed(_ note: Int, in scale: Key?) -> Bool {
        guard let scale else { return true }
        return (scale.minor ? [0, 2, 3, 5, 7, 8, 10, 11] : [0, 2, 4, 5, 7, 9, 11]).contains(((note - scale.note) % 12 + 12) % 12)
    }

    /// The same for what this one goes to.
    public func isAllowed(_ note: Int) -> Bool { intonation?.contains(note) ?? Self.isAllowed(note, in: scale) }

    /// Where a note sounds: with a makam it is not always where a piano has it.
    public func place(of note: Int) -> Double { intonation?.place(of: note) ?? Double(note) }

    /// The note that it is to be, as it is heard.
    public func target(of note: SungNote) -> Int {
        if let chosen = note.chosen { return chosen }
        let heard = note.key + transposed
        if let intonation { return intonation.nearest(to: heard, onlyMakam: true).key }
        let near = Int(heard.rounded())
        return (near - 3...near + 3).filter { Self.isAllowed($0, in: scale) }.min { abs(Double($0) - heard) < abs(Double($1) - heard) } ?? near
    }

    /// In semitones, for each place in `SungPitch.keys`.
    public var shifts: [Double] {
        var shifts = [Double?](repeating: nil, count: pitch.keys.count)
        for note in notes {
            // One that the user has chosen goes all the way.
            let way = note.chosen == nil ? strength : 1, middle = place(of: target(of: note)) - transposed - note.key
            for index in note.span {
                let around = max(note.span.lowerBound, index - 2)..<min(note.span.upperBound, index + 3)
                let sung = around.reduce(0) { $0 + (pitch.keys[$1] ?? note.key) } / Double(around.count)
                shifts[index] = way * middle - flatness * strength * (sung - note.key)
            }
        }
        // Between two notes it goes from one to the other.
        for stretch in pitch.stretches {
            var last: Int?
            for index in stretch where shifts[index] != nil {
                if let last, index - last > 1 {
                    for gap in last + 1..<index { shifts[gap] = shifts[last]! + (shifts[index]! - shifts[last]!) * Double(gap - last) / Double(index - last) }
                } else if last == nil {
                    for gap in stretch.lowerBound..<index { shifts[gap] = shifts[index] }
                }
                last = index
            }
            if let last { for gap in last..<stretch.upperBound { shifts[gap] = shifts[last] } }
            // And never at once, which would click.
            let soft = flatness > 0.9 ? 1 : 3, now = stretch.map { shifts[$0] ?? 0 }
            for place in now.indices {
                let around = max(0, place - soft)...min(now.count - 1, place + soft)
                shifts[stretch.lowerBound + place] = around.reduce(0) { $0 + now[$1] } / Double(around.count)
            }
        }
        return shifts.map { $0 ?? 0 }
    }

    /// The pitch afterwards, as it is heard.
    public var result: [Double?] { zip(pitch.keys, shifts).map { key, shift in key.map { $0 + shift + transposed } } }
}
