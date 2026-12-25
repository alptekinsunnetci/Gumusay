// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// How somebody plays: how much too late or too early each sixteenth of a bar
/// comes, and how loud it is. Taken from one clip, for others.
public struct Groove: Equatable, Sendable {
    /// For each sixteenth of the bar, in quarter notes; below 0 it is early.
    public private(set) var late: [Double]
    /// For each sixteenth how much louder it is than the others, as a
    /// velocity. nil where nothing was played.
    public private(set) var accents: [Double?]

    static let step = 0.25
    /// So many hits at least tell something.
    static let fewest = 4

    /// Hits with their places in quarter notes from the beginning of their
    /// bar, of bars of so many quarter notes. nil if there are too few.
    public init?(hits: [(place: Double, loudness: Double)], bar: Double) {
        let count = Int((bar / Self.step).rounded())
        guard hits.count >= Self.fewest, count > 0 else { return nil }
        var steps = [[(late: Double, loudness: Double)]](repeating: [], count: count)
        for hit in hits {
            let step = Int((hit.place / Self.step).rounded())
            steps[((step % count) + count) % count].append((hit.place - Double(step) * Self.step, hit.loudness))
        }
        // An eighth that swings a lot lies nearer to the next sixteenth. There
        // is none that swings if somebody plays the eighth itself.
        for beat in stride(from: 0, to: count - 3, by: 4) where steps[beat + 2].isEmpty && !steps[beat + 3].isEmpty {
            guard Self.middle(steps[beat + 3].map(\.late)) < -0.04 else { continue }
            steps[beat + 2] = steps[beat + 3].map { ($0.late + Self.step, $0.loudness) }
            steps[beat + 3] = []
        }
        let average = hits.map(\.loudness).reduce(0, +) / Double(hits.count)
        accents = steps.map { $0.isEmpty ? nil : Self.middle($0.map(\.loudness)) - average }
        let known = steps.map { $0.isEmpty ? nil : Self.middle($0.map(\.late)) }
        // What was not played is like the same place in the other beats.
        var filled = known.indices.map { index -> Double? in
            if let own = known[index] { return own }
            let same = stride(from: index % 4, to: count, by: 4).compactMap { known[$0] }
            return same.isEmpty ? nil : Self.middle(same)
        }
        // Sixteenths around an eighth that swings make room for it.
        for index in stride(from: 1, to: count, by: 2) where filled[index] == nil {
            let eighth = index - index % 4 + 2
            if eighth < count { filled[index] = (filled[eighth] ?? 0) / 2 }
        }
        late = filled.map { $0 ?? 0 }
    }

    private static func middle(_ values: [Double]) -> Double {
        let sorted = values.sorted(), half = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2
    }

    /// Where a note at a place in its bar goes, and how much louder it gets.
    /// Notes between the sixteenths, such as triplets, stay where they are.
    func change(at place: Double) -> (later: Double, louder: Double) {
        let step = Int((place / Self.step).rounded()), index = ((step % late.count) + late.count) % late.count
        let off = place - Double(step) * Self.step
        // A triplet lies much nearer to the second and the fourth sixteenth of
        // a beat than to the others.
        guard abs(off) < (step % 2 == 0 ? 0.075 : 0.042) else { return (0, 0) }
        return (late[index] - off, accents[index] ?? 0)
    }
}

extension Project {
    /// How the notes of a clip are played; nil if there are too few.
    public func groove(of clip: Clip) -> Groove? {
        let map = tempoMap, origin = origin(of: clip), heard = heardQuarters(of: clip)
        // Of a chord only the first note counts, with the loudest of them.
        let notes = clip.notes.filter { heard.contains($0.start) }
        return groove(NoteShape.chords(notes, within: 0.04).map { chord in
            (origin + chord.map { notes[$0].start }.min()!, Double(chord.map { notes[$0].velocity }.max()!))
        }, map)
    }

    /// The same for the hits in a sound, with their times in the song.
    public func groove(of hits: [PlayedHit]) -> Groove? {
        guard hits.count >= Groove.fewest else { return nil }
        let map = tempoMap, average = hits.map(\.strength).reduce(0, +) / Double(hits.count)
        let spread = (hits.map { ($0.strength - average) * ($0.strength - average) }.reduce(0, +) / Double(hits.count)).squareRoot()
        // Hits that are nearly the same have no accents.
        let scale = max(spread, 0.25 * average)
        return groove(hits.map { (map.quarters(at: $0.time), scale > 0 ? 80 + 14 * min(max(-2, ($0.strength - average) / scale), 2) : 80) }, map)
    }

    private func groove(_ hits: [(quarter: Double, loudness: Double)], _ map: TempoMap) -> Groove? {
        guard let first = hits.first else { return nil }
        return Groove(hits: hits.map { (map.placeInBar(ofQuarter: $0.quarter), $0.loudness) }, bar: map.part(atQuarter: first.quarter).barLength)
    }
}

extension TempoMap {
    /// Quarter notes since the last bar began.
    public func placeInBar(ofQuarter quarter: Double) -> Double {
        let part = part(atQuarter: quarter), bar = part.barLength
        let place = quarter - part.quarter
        return place - (place / bar).rounded(.down) * bar
    }
}
