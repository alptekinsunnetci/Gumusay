// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A chord as musicians write it: "C", "F#m", "Bb7".
public struct Chord: Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case major = "", minor = "m", seventh = "7", minorSeventh = "m7", majorSeventh = "maj7"
        case suspended = "sus4", second = "sus2", diminished = "dim", halfDiminished = "m7b5", augmented = "aug"

        /// The semitones from the root up.
        var notes: [Int] {
            switch self {
            case .major: [0, 4, 7]
            case .minor: [0, 3, 7]
            case .seventh: [0, 4, 7, 10]
            case .minorSeventh: [0, 3, 7, 10]
            case .majorSeventh: [0, 4, 7, 11]
            case .suspended: [0, 5, 7]
            case .second: [0, 2, 7]
            case .diminished: [0, 3, 6]
            case .halfDiminished: [0, 3, 6, 10]
            case .augmented: [0, 4, 8]
            }
        }

        /// Other ways in which people write them.
        fileprivate static let others: [String: Kind] = [
            "maj": .major, "M": .major, "min": .minor, "-": .minor, "dom7": .seventh, "min7": .minorSeventh, "-7": .minorSeventh,
            "M7": .majorSeventh, "Δ": .majorSeventh, "Δ7": .majorSeventh, "sus": .suspended, "°": .diminished, "o": .diminished,
            "ø": .halfDiminished, "ø7": .halfDiminished, "+": .augmented,
        ]
    }

    /// 0 is C, 11 is B.
    public let root: Int
    public let kind: Kind

    public init(root: Int, kind: Kind = .major) { (self.root, self.kind) = ((root % 12 + 12) % 12, kind) }

    /// nil if it is not the name of a chord that is known here.
    public init?(_ text: String) {
        var rest = Substring(text.trimmingCharacters(in: .whitespaces))
        guard let letter = rest.popFirst()?.uppercased(), let note = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11, "H": 11][letter] else { return nil }
        var root = note
        while let sign = rest.first, "#♯b♭".contains(sign) {
            root += "#♯".contains(sign) ? 1 : -1
            rest.removeFirst()
        }
        let kind = String(rest).trimmingCharacters(in: .whitespaces)
        guard let known = Kind(rawValue: kind) ?? Kind.others[kind] else { return nil }
        self.init(root: root, kind: known)
    }

    private static let sharps = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    private static let flats = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

    /// In a key with flats its black notes are flats, and in one with sharps
    /// sharps.
    public func name(in key: Key? = nil) -> String {
        guard let key else { return Key.notes[root] + kind.rawValue }
        // The major key with the same notes.
        let major = (key.note + (key.minor ? 3 : 0)) % 12
        let names = [5, 10, 3, 8, 1].contains(major) ? Self.flats : major == 0 ? Key.notes : Self.sharps
        return names[root] + kind.rawValue
    }

    public func transposed(by semitones: Int) -> Chord { Chord(root: root + semitones, kind: kind) }
}

extension Key {
    /// Whether all notes of a chord are in it. In a minor key the major chord
    /// on the fifth note is as usual as if it were.
    func has(_ chord: Chord) -> Bool {
        let steps = minor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11]
        return minor && chord == Chord(root: note + 7) || chord.kind.notes.allSatisfy { steps.contains((chord.root + $0 - note + 12) % 12) }
    }
}

/// A chord that is heard, from a time on; nil where there is none.
public struct HeardChord: Equatable, Sendable {
    public var time: Double
    public var chord: Chord?

    public init(time: Double, chord: Chord?) { (self.time, self.chord) = (time, chord) }
}

/// Finds the chords that explain best which notes sound in each beat, if they
/// do not change more often than music does.
///
/// Its numbers were chosen with 46 annotated recordings; see
/// docs/ARCHITECTURE.md.
enum ChordFinder {
    /// How much of each of the twelve notes sounds in a beat, of all and of
    /// the bass.
    struct Beat {
        var all: [Double], bass: [Double]
        /// Chords change most often there.
        var beginsBar: Bool
    }

    private static let chords = [Chord.Kind.major, .minor].flatMap { kind in (0..<12).map { Chord(root: $0, kind: kind) } }
    /// What sounds when a chord is played. Each note that is heard brings its
    /// overtones, first of all the fifth.
    private static func shapes(overtones: [(note: Int, share: Double)]) -> [[Double]] {
        chords.map { chord in
            var shape = [Double](repeating: 0, count: 12)
            for (note, strength) in zip(chord.kind.notes, [1, 1.4, 1]) {
                for overtone in overtones { shape[(chord.root + note + overtone.note) % 12] += strength * overtone.share }
            }
            return normal(shape)
        }
    }
    private static let heardShapes = shapes(overtones: [(0, 1), (7, 0.3), (4, 0.09)]), writtenShapes = shapes(overtones: [(0, 1)])
    private static let bassShapes = chords.map { chord -> [Double] in
        var shape = [Double](repeating: 0, count: 12)
        for (note, strength) in zip(chord.kind.notes, [1, 0.15, 0.4]) { shape[(chord.root + note) % 12] += strength }
        return normal(shape)
    }
    /// How well a beat fits no chord: the better, the more alike the notes in
    /// the beats around it are, as they are in the noise of drums.
    private static func none(flatness: Double) -> Double { 0.9 + 2 * (flatness - 0.75) }
    /// In silence there is none, but in a rest of one beat the chord goes on.
    private static let silence = 0.12
    /// How much better chords fit that have only notes of the key.
    private static let inKey = 0.06
    private static let sharpness = 6.0, change = 1.3, changeAtBar = 0.4

    private static func normal(_ values: [Double]) -> [Double] {
        let length = values.reduce(0) { $0 + $1 * $1 }.squareRoot() + 1e-6
        return values.map { $0 / length }
    }

    private static func alike(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }

    /// The most likely chord of each beat. Of notes that are known the bass
    /// says less, because it may be another one than the root.
    static func chords(of beats: [Beat], key: Key?, areWritten: Bool = false) -> [Chord?] {
        guard !beats.isEmpty else { return [] }
        let bonus = chords.map { key?.has($0) == true ? inKey : 0 }
        let shapes = areWritten ? writtenShapes : heardShapes, bassWeight = areWritten ? 0.2 : 0.5
        let none = chords.count
        let levels = beats.map { $0.all.reduce(0, +) }, quiet = max(1e-6, 0.25 * levels.sorted()[levels.count / 2])
        let flatness = beats.map { beat in
            let sum = normal(beat.all).reduce(0, +)
            return sum * sum / 12
        }
        // The best way to each chord, beat by beat (Viterbi).
        var scores = [Double](repeating: 0, count: none + 1), ways: [[Int]] = []
        for (number, beat) in beats.enumerated() {
            let (all, bass) = (normal(beat.all), normal(beat.bass)), isQuiet = levels[number] <= quiet
            let around = flatness[max(0, number - 4)...min(beats.count - 1, number + 4)]
            let noFit = isQuiet ? silence : Self.none(flatness: around.reduce(0, +) / Double(around.count))
            let best = scores.indices.max { scores[$0] < scores[$1] }!
            let changed = scores[best] - (beat.beginsBar ? changeAtBar : change)
            ways.append(scores.indices.map { scores[$0] >= changed ? $0 : best })
            scores = scores.indices.map { index in
                let fit = index == none ? noFit : isQuiet ? 0 : alike(all, shapes[index]) + bassWeight * alike(bass, bassShapes[index]) + bonus[index]
                return max(scores[index], changed) + sharpness * fit
            }
        }
        var state = scores.indices.max { scores[$0] < scores[$1] }!
        var found: [Chord?] = []
        for way in ways.reversed() {
            found.append(state == none ? nil : chords[state])
            state = way[state]
        }
        return found.reversed()
    }

    /// Only where they change.
    static func changes(_ chords: [Chord?], at times: [Double]) -> [HeardChord] {
        zip(times, chords).reduce(into: []) { changes, next in
            if changes.isEmpty ? next.1 != nil : changes[changes.count - 1].chord != next.1 { changes.append(HeardChord(time: next.0, chord: next.1)) }
        }
    }
}

extension Project {
    /// The chord from a time on, to the next mark; nil if there is none.
    public struct ChordMark: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public internal(set) var chord: Chord?
        public internal(set) var start: Double

        init(id: UUID = UUID(), chord: Chord?, start: Double) { (self.id, self.chord, self.start) = (id, chord, start) }

        private enum CodingKeys: CodingKey { case id, chord, start }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(UUID.self, forKey: .id)
            start = try values.decode(Double.self, forKey: .start)
            // One that only a later version knows is none.
            chord = try values.decodeIfPresent(String.self, forKey: .chord).flatMap(Chord.init)
        }

        public func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(id, forKey: .id)
            try values.encode(start, forKey: .start)
            try values.encodeIfPresent(chord?.name(), forKey: .chord)
        }
    }

    public func chordMark(_ id: UUID) -> ChordMark? { chords.first { $0.id == id } }

    /// What is played at a time, and from when to when.
    public func chordMark(at time: Double) -> ChordMark? { chords.last { $0.start <= time + 0.000_1 } }

    /// A chord with its end.
    public struct ChordSpan: Identifiable, Sendable {
        public let mark: ChordMark
        public let chord: Chord
        public let end: Double
        public var id: UUID { mark.id }
        public var start: Double { mark.start }
    }

    /// Where each of them is, without those that say that there is none. The
    /// last one goes to the end of the song, but is at least a bar long.
    public var chordSpans: [ChordSpan] {
        chords.indices.compactMap { index in
            let mark = chords[index]
            guard let chord = mark.chord else { return nil }
            return ChordSpan(mark: mark, chord: chord, end: index + 1 < chords.count ? chords[index + 1].start : max(length, mark.start + tempo(at: mark.start).bar))
        }
    }

    // MARK: - Changing them

    /// Another chord from a time on, up to where it changes next.
    @discardableResult
    public mutating func setChord(_ chord: Chord, at time: Double) -> UUID {
        let time = max(0, time)
        if let index = chords.firstIndex(where: { abs($0.start - time) < Self.shortestChord }) {
            chords[index].chord = chord
            return chords[index].id
        }
        let mark = ChordMark(chord: chord, start: time)
        chords.append(mark)
        chords.sort { $0.start < $1.start }
        return mark.id
    }

    public mutating func setChord(_ chord: Chord, of id: UUID) {
        if let index = chords.firstIndex(where: { $0.id == id }) { chords[index].chord = chord }
    }

    /// The one before it goes on instead.
    public mutating func removeChord(_ id: UUID) {
        chords.removeAll { $0.id == id }
        if let first = chords.firstIndex(where: { $0.chord != nil }) { chords.removeFirst(first) } else { chords = [] }
    }

    public mutating func removeChords() { chords = [] }

    /// Lets a chord begin at another time, but not beyond its neighbours.
    public mutating func moveChord(_ id: UUID, to time: Double) {
        guard let index = chords.firstIndex(where: { $0.id == id }) else { return }
        let first = index > 0 ? chords[index - 1].start + Self.shortestChord : 0
        let last = index + 1 < chords.count ? chords[index + 1].start - Self.shortestChord : .infinity
        chords[index].start = max(first, min(time, last))
    }

    static let shortestChord = 0.05

    /// Those of a part of the song become what was heard in it. Times are in
    /// the song. What was heard a hair beside a beat is on it.
    mutating func setChords(_ heard: [HeardChord], in part: Range<Double>) {
        // What comes after the part stays as it was.
        let map = tempoMap
        let after = part.upperBound < length - 0.001 ? [HeardChord(time: part.upperBound, chord: chordMark(at: part.upperBound)?.chord)] : []
        var new = chords.filter { $0.start < part.lowerBound - Self.shortestChord }
        for next in heard + after {
            let time = max(part.lowerBound, min(next.time, part.upperBound))
            let beat = map.nearestBeat(to: time)
            let start = abs(beat - time) < 0.08 ? beat : time
            // Two in the same place: the later one is meant.
            while let last = new.last, last.start > start - Self.shortestChord, last.start >= part.lowerBound - 0.08 { new.removeLast() }
            if new.last?.chord != next.chord { new.append(ChordMark(chord: next.chord, start: start)) }
        }
        chords = new + chords.filter { $0.start > part.upperBound + Self.shortestChord }
    }

    /// Those that were heard in a clip; their times are from its beginning.
    public mutating func setChords(_ heard: [HeardChord], ofClip id: UUID) {
        guard let clip = clip(id) else { return }
        setChords(heard.map { HeardChord(time: clip.start + $0.time, chord: $0.chord) }, in: clip.start..<clip.end)
    }

    mutating func moveChords(by seconds: Double) {
        // Of those that were before the beginning only the last is heard.
        for index in chords.indices { chords[index].start = max(0, chords[index].start + seconds) }
        while chords.count > 1, chords[1].start == 0 { chords.removeFirst() }
    }

    /// In the pieces that a song is put together from.
    mutating func arrangeChords(_ places: [(part: Range<Double>, shift: Double)]) {
        var known: Set<UUID> = [], new: [ChordMark] = []
        for (part, shift) in places {
            var own = chords.filter { part.contains($0.start) }
            // The chord that sounds where a piece begins.
            if own.first?.start != part.lowerBound {
                own.insert(ChordMark(id: UUID(), chord: chords.last { $0.start < part.lowerBound }?.chord, start: part.lowerBound), at: 0)
            }
            for mark in own where mark.chord != new.last?.chord {
                new.append(ChordMark(id: known.insert(mark.id).inserted ? mark.id : UUID(), chord: mark.chord, start: mark.start + shift))
            }
        }
        chords = new
    }

    /// The beats of the project as they are in the file of a clip, from where
    /// the clip begins; for finding its chords. nil if nobody has chosen a
    /// tempo: then those that are heard say more.
    public func grid(in clip: Clip) -> HeardTempo? {
        let map = tempoMap, tempo = map.tempo(at: clip.start)
        // What is heard cannot change its tempo either.
        guard map.part(at: clip.start) == map.part(at: clip.end - 0.001), tempo.bpm != Tempo().bpm || clip.tempo != nil else { return nil }
        let bar = (map.barEnd(at: clip.start) - clip.start) * clip.speed
        return HeardTempo(bpm: 60 / tempo.quarter / clip.speed, firstBar: max(0, bar), isSteady: true)
    }

    // MARK: - Chords and notes

    /// Finds the chords of clips with notes, for each beat of the project.
    /// Returns whether there are any.
    @discardableResult
    public mutating func findChords(ofNotes ids: Set<UUID>) -> Bool {
        let map = tempoMap
        var beats: [ChordFinder.Beat] = [], from = Double.infinity, to = 0.0
        var notes: [(start: Double, end: Double, pitch: Int)] = []
        for track in tracks where track.instrument?.isDrums == false {
            for clip in track.clips where ids.contains(clip.id) {
                (from, to) = (min(from, clip.start), max(to, clip.end))
                let origin = map.quarters(at: clip.start - clip.offset)
                for note in clip.notes {
                    let (first, last) = (max(map.seconds(at: origin + note.start), clip.start), min(map.seconds(at: origin + note.end), clip.end))
                    if last > first { notes.append((first, last, note.pitch)) }
                }
            }
        }
        guard !notes.isEmpty else { return false }
        // From the beat on in which the first of them begins.
        let lines = map.lines(from: map.barStart(at: from), to: map.barEnd(at: to)) { $0.beat }
        let first = lines.lastIndex { $0 <= from + 0.001 } ?? 0
        let times = lines[first...].filter { $0 < to - 0.001 }
        beats = zip(times, times.dropFirst() + [map.barEnd(at: to)]).map { begin, end in
            var own = ChordFinder.Beat(all: .init(repeating: 0, count: 12), bass: .init(repeating: 0, count: 12),
                                       beginsBar: abs(map.barStart(at: begin) - begin) < 0.001)
            let sounding = notes.filter { $0.start < end - 0.001 && $0.end > begin + 0.001 }
            for note in sounding { own.all[note.pitch % 12] += (min(note.end, end) - max(note.start, begin)) / (end - begin) }
            if let lowest = sounding.map(\.pitch).min() { own.bass[lowest % 12] = 1 }
            own.all = own.all.map { $0.squareRoot() }
            return own
        }
        let heard = ChordFinder.changes(ChordFinder.chords(of: beats, key: key, areWritten: true), at: times)
        guard !heard.isEmpty else { return false }
        setChords(heard, in: from..<to)
        return true
    }

    /// A new track that plays the chords, each from its beginning to its end.
    /// Returns it.
    @discardableResult
    public mutating func addChordTrack(name: String, instrument: Effect) -> UUID? {
        let spans = chordSpans
        guard let first = spans.first, let last = spans.last else { return nil }
        let map = tempoMap, from = map.barStart(at: first.start)
        let track = addTrack(name: name, instrument: instrument)
        guard let clip = addClip(on: track, start: from, length: last.end - from) else { return nil }
        var before: [Int] = [], notes: [Note] = []
        for span in spans {
            // As a hand would play it: with short ways from the last one, and
            // the root below.
            let hand = Self.hand(for: span.chord, after: before)
            before = hand
            let start = map.quarters(at: span.start) - map.quarters(at: from), length = map.quarters(at: span.end) - map.quarters(at: span.start)
            for pitch in [36 + span.chord.root] + hand { notes.append(Note(start: start, length: length, pitch: pitch, velocity: 80)) }
        }
        setNotes(notes, of: clip)
        return track
    }

    /// The notes of a chord around the middle C, nearest to those before.
    static func hand(for chord: Chord, after before: [Int]) -> [Int] {
        let middle = before.isEmpty ? 62.0 : Double(before.reduce(0, +)) / Double(before.count)
        let ways = chord.kind.notes.indices.flatMap { turn -> [[Int]] in
            // Each note once at the bottom, in two octaves.
            let notes = chord.kind.notes.indices.map { index in
                let place = turn + index, count = chord.kind.notes.count
                return chord.root + chord.kind.notes[place % count] + 12 * (place / count)
            }
            return [36, 48, 60].map { octave in notes.map { $0 + octave } }
        }
        func way(_ notes: [Int]) -> Double {
            let own = Double(notes.reduce(0, +)) / Double(notes.count)
            // Not away from the middle of the keyboard, however the song goes.
            return abs(own - middle) + 0.5 * abs(own - 62)
        }
        return ways.min { way($0) < way($1) }!.sorted()
    }
}
