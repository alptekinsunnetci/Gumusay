// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// How notes are to be played: nearer to the grid or looser, softer, shorter,
/// strummed or in a key. Always calculated from the notes as they were, so
/// that a slider can go back.
public struct NoteShape: Equatable, Sendable {
    /// How far notes go to the grid: 0 not at all, 1 onto it.
    public var tightness = 0.0
    /// How far they are thrown off again, in milliseconds.
    public var looseness = 0.0
    /// How much their velocities differ by chance.
    public var liveliness = 0.0
    /// 0 makes all of them equally loud, 2 doubles the differences.
    public var dynamics = 1.0
    /// Added to every velocity.
    public var loudness = 0.0
    public var length = 1.0
    /// Every note goes on until the next one begins.
    public var legato = false
    /// Between two strings of a chord, in milliseconds; below 0 from the
    /// highest to the lowest.
    public var strum = 0.0
    /// Every note goes to the nearest one of the key.
    public var key: Key?
    /// Played like something else, and how much.
    public var groove: Groove?
    public var grooveAmount = 1.0

    public init() {}

    public static let loosest = 40.0, slowestStrum = 60.0

    /// `grid` is where the lines are. `quarter` says how many seconds a quarter
    /// note has at a time of the clip, `inBar` how far it is from the beginning
    /// of its bar.
    public func applied(to all: [Note], _ ids: Set<UUID>, grid: BeatGrid, quarter: (Double) -> Double, inBar: (Double) -> Double = { $0 }) -> [Note] {
        var notes = all.filter { ids.contains($0.id) }
        guard !notes.isEmpty else { return all }
        let old = notes, average = Double(notes.map(\.velocity).reduce(0, +)) / Double(notes.count)
        for i in notes.indices {
            let note = old[i]
            if let key { notes[i].pitch = key.nearest(to: note.pitch) }
            if tightness > 0, let cell = grid.cell(at: note.start) { notes[i].start += tightness * (grid.time(of: cell) - note.start) }
            var louder = 0.0
            if let groove {
                let change = groove.change(at: inBar(notes[i].start))
                notes[i].start += grooveAmount * change.later
                louder = grooveAmount * change.louder
            }
            let chance = Self.chance(note.id)
            let velocity = average + (Double(note.velocity) - average) * dynamics + loudness + louder + chance.loud * liveliness
            notes[i].velocity = min(max(1, Int(velocity.rounded())), 127)
            notes[i].start += chance.time * looseness / 1000 / quarter(note.start)
            notes[i].length = max(Note.shortest, note.length * length)
        }
        // The notes of a chord, which also began together before.
        for chord in Self.chords(old) {
            let strings = chord.sorted { old[$0].pitch < old[$1].pitch }
            for (place, i) in (strum < 0 ? strings.reversed() : strings).enumerated() {
                let late = Double(place) * abs(strum) / 1000 / quarter(old[i].start)
                notes[i].start += late
                notes[i].length = max(Note.shortest, notes[i].length - late)
            }
        }
        if legato {
            let chords = Self.chords(old)
            for (chord, next) in zip(chords, chords.dropFirst()) {
                let end = next.map { notes[$0].start }.min()!
                for i in chord { notes[i].length = max(Note.shortest, end - notes[i].start) }
            }
        }
        // Later, but not beyond the end of the clip, which would get longer.
        for i in notes.indices where old[i].end <= grid.end + 0.001 && notes[i].start > old[i].start && notes[i].end > grid.end {
            let wanted = old[i].start + notes[i].length
            notes[i].length = max(Note.shortest, min(notes[i].length, max(grid.end, wanted) - notes[i].start))
        }
        // Not before the clip, if they were not there already.
        let first = grid.cells.first?.start ?? -.infinity
        for i in notes.indices where notes[i].start < first { notes[i].start = max(notes[i].start, min(first, old[i].start)) }
        let new = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        return all.map { new[$0.id] ?? $0 }
    }

    /// The same for a note every time, so that a slider only makes it larger.
    /// Most are near 0; none is beyond 1.
    private static func chance(_ id: UUID) -> (time: Double, loud: Double) {
        // Mixes the bytes first: some ids count up.
        func mixed(_ seed: UInt64) -> Double {
            var x = withUnsafeBytes(of: id.uuid) { $0.reduce(seed) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 } }
            x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
            x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((x ^ (x >> 31)) >> 11) / Double(1 << 53)
        }
        func bell(_ seed: UInt64) -> Double { mixed(seed) + mixed(seed &+ 1) - 1 }
        return (bell(0xCBF2_9CE4_8422_2325), bell(0x9E37_79B9_7F4A_7C15))
    }

    /// The indices of the notes that begin together, in the order of time.
    static func chords(_ notes: [Note], within: Double = 0.06) -> [[Int]] {
        var chords: [[Int]] = [], begin = -Double.infinity
        for i in notes.indices.sorted(by: { (notes[$0].start, notes[$0].pitch) < (notes[$1].start, notes[$1].pitch) }) {
            if notes[i].start - begin <= within { chords[chords.count - 1].append(i) } else {
                chords.append([i])
                begin = notes[i].start
            }
        }
        return chords
    }
}

extension Key {
    private var steps: [Int] { minor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11] }

    /// The nearest note of the scale; of two the lower one.
    public func nearest(to pitch: Int) -> Int {
        let scale = steps
        for distance in 0...2 {
            for near in [pitch - distance, pitch + distance] where 0...127 ~= near && scale.contains(((near - note) % 12 + 12) % 12) { return near }
        }
        return pitch
    }
}

public enum Arpeggio: CaseIterable, Sendable {
    case up, down, upAndDown

    /// Plays the notes of each chord one after the other, for as long as the
    /// chord lasted. Single notes stay. Returns the ids of what is new too.
    public func applied(to all: [Note], _ ids: Set<UUID>, step: Double) -> (notes: [Note], new: Set<UUID>) {
        let selected = all.filter { ids.contains($0.id) }
        guard step > 0 else { return (all, ids) }
        var result = all.filter { !ids.contains($0.id) }, new: Set<UUID> = []
        for chord in NoteShape.chords(selected) {
            var strings = chord.map { selected[$0] }.sorted { $0.pitch < $1.pitch }
            guard strings.count > 1, let begin = strings.map(\.start).min(), let end = strings.map(\.end).max() else {
                result += strings
                new.formUnion(strings.map(\.id))
                continue
            }
            switch self {
            case .up: break
            case .down: strings.reverse()
            case .upAndDown: strings += strings.dropFirst().dropLast().reversed()
            }
            // At least one, and none that is only a rest of a step.
            for i in 0..<max(1, Int(((end - begin) / step + 0.01).rounded(.down))) {
                let string = strings[i % strings.count]
                let note = Note(start: begin + Double(i) * step, length: step, pitch: string.pitch, velocity: string.velocity)
                result.append(note)
                new.insert(note.id)
            }
        }
        return (result, new)
    }

    public var name: String {
        switch self {
        case .up: L("Yukarı")
        case .down: L("Aşağı")
        case .upAndDown: L("Yukarı ve aşağı")
        }
    }
}
