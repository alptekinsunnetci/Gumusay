// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The notes of tracks as they are written on staves. What was played freely
/// goes to the nearest sixteenth or triplet, and a staff has one voice: a note
/// that is held under others ends where the next one begins.
public struct Score: Equatable, Sendable {
    /// Times are counted in these: a twelfth of a quarter note, in which
    /// sixteenths and triplets are whole numbers.
    public static let quarter = 12

    public enum Clef: Equatable, Sendable { case treble, trebleLow, bass, bassLow, drums }

    /// Whoever will play it. Some instruments read other notes than they sound.
    /// Turkish music has the last note of a makam always in the same place, and
    /// signs for commas.
    public enum Reader: Int, CaseIterable, Sendable {
        case concert = 0, bFlat = 2, f = 7, eFlat = 9, makam = -1
    }

    /// Notes that begin and end together, or a rest if there are none.
    public struct Event: Equatable, Sendable {
        /// From the beginning of the bar.
        public internal(set) var start, length: Int
        public internal(set) var pitches: [Int]
        /// It goes on from the one before, and into the next.
        public internal(set) var isHeld = false, goesOn = false
        /// Three in the time of two.
        public internal(set) var isTriplet = false
        /// The word that is sung.
        public internal(set) var word: String?
        public var end: Int { start + length }
        var isRest: Bool { pitches.isEmpty }
    }

    public struct Staff: Equatable, Sendable {
        public let clef: Clef
        /// One for each bar.
        public internal(set) var bars: [[Event]]
    }

    public struct Part: Equatable, Sendable {
        public let name: String
        /// Its sound in General MIDI, from 0 on, if one is like it.
        public var program: Int?
        public let staves: [Staff]
    }

    public struct Bar: Equatable, Sendable {
        public let tempo: Tempo
        /// It has another signature, or another speed, than the one before.
        public let changesSignature, changesSpeed: Bool
        /// How its beats belong together, in units of time.
        public let beats: [Int]
        public internal(set) var chords: [(start: Int, chord: Chord)] = []
        public internal(set) var section: String?
        public var length: Int { beats.reduce(0, +) }

        public static func == (a: Bar, b: Bar) -> Bool {
            a.tempo == b.tempo && a.beats == b.beats && a.section == b.section && a.changesSignature == b.changesSignature && a.changesSpeed == b.changesSpeed
                && a.chords.map(\.start) == b.chords.map(\.start) && a.chords.map(\.chord) == b.chords.map(\.chord)
        }
    }

    public let title: String
    /// Of what is written.
    public let key: Key?
    public let reader: Reader
    /// How many semitones above what is heard it is written.
    public let up: Int
    /// If it is written with its commas.
    public let makam: Makam?
    public internal(set) var bars: [Bar]
    public let parts: [Part]

    /// More than this nobody prints, and it would take long to draw.
    public static let mostBars = 1000

    /// The tracks that can be written down.
    public static func tracks(of project: Project) -> [UUID] {
        project.tracks.filter { track in track.instrument != nil && track.instrument?.sample?.pads == nil && track.clips.contains { !$0.notes.isEmpty && !$0.mute } }.map(\.id)
    }

    public init(_ project: Project, tracks: [UUID], title: String = "", withChords: Bool = true, withLyrics: Bool = true, for reader: Reader = .concert) {
        let map = project.tempoMap
        let chosen = project.tracks.filter { tracks.contains($0.id) }
        let makam = reader == .makam ? project.intonation?.makam : nil
        var up = reader == .makam ? 0 : reader.rawValue
        if let makam, let tonic = project.intonation?.tonic {
            // In the octave in which the first track fits on the staff.
            up = makam.written - tonic
            let melody = chosen.first { !$0.isDrums && $0.clips.contains { !$0.notes.isEmpty } }?.clips.flatMap(\.notes).map(\.pitch).sorted() ?? []
            if !melody.isEmpty { up += Int((Double(72 - melody[melody.count / 2] - up) / 12).rounded()) * 12 }
        }
        /// In quarters of the song.
        let played = chosen.map { track in
            track.clips.filter { !$0.mute }.flatMap { clip in
                clip.heardNotes(map).map { note in
                    Played(start: map.quarters(at: clip.start + note.start), end: map.quarters(at: clip.start + note.start + note.length), pitch: track.isDrums ? note.pitch : min(127, max(0, note.pitch + up)))
                }
            }.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
        }
        let last = played.joined().map(\.end).max() ?? 0
        let count = min(Self.mostBars, max(1, map.bar(at: max(0, map.seconds(at: last) - 0.02)) + 1))
        var bars: [Bar] = [], before: Tempo?
        for index in 0..<count {
            let tempo = map.tempo(at: map.start(ofBar: index) + 0.001)
            bars.append(Bar(tempo: tempo, changesSignature: before.map { $0.beats != tempo.beats || $0.unit != tempo.unit } ?? true,
                            changesSpeed: before?.bpm != tempo.bpm, beats: Self.beats(of: tempo, project.groups(of: tempo)?.groups)))
            before = tempo
        }
        let starts = (0...count).map { map.quarters(at: map.start(ofBar: $0)) }
        /// The bar that something is in, and where, to the nearest sixteenth.
        func place(_ time: Double) -> (bar: Int, at: Int)? {
            let quarter = map.quarters(at: time)
            guard let bar = starts.lastIndex(where: { $0 <= quarter + 0.12 }), bar < count else { return nil }
            return (bar, min(bars[bar].length - 3, max(0, Int(((quarter - starts[bar]) * 4).rounded()) * 3)))
        }
        if withChords {
            for span in project.chordSpans {
                guard let (bar, at) = place(span.start) else { continue }
                bars[bar].chords.removeAll { $0.start == at }
                bars[bar].chords.append((at, Chord(root: span.chord.root + up, kind: span.chord.kind)))
            }
        }
        for section in project.sections {
            if let (bar, _) = place(section.start) { bars[bar].section = section.name }
        }
        var parts = zip(chosen, played).map { track, notes in
            Self.part(track, notes, bars, starts)
        }
        // The words go to the voice: the first part that is one, if there is
        // more than one.
        if withLyrics, !project.lyrics.isEmpty,
           let index = chosen.firstIndex(where: { MixBalance.namedRole(of: $0) == .vocals }) ?? (chosen.count == 1 && !chosen[0].isDrums ? 0 : nil) {
            var staves = parts[index].staves
            staves[0] = Self.sung(project.lyrics.flatMap(\.words).map { ($0.text, map.quarters(at: $0.start)) }, on: staves[0], starts)
            parts[index] = Part(name: parts[index].name, program: parts[index].program, staves: staves)
        }
        (self.title, self.reader, self.bars, self.parts) = (title, reader, bars, parts)
        (self.up, self.makam) = (up, makam)
        key = makam != nil ? nil : project.key.map { Key(note: ($0.note + up) % 12, minor: $0.minor) }
    }

    // MARK: - Beats

    /// Where somebody who reads looks for a beat.
    static func beats(of tempo: Tempo, _ groups: [Int]?) -> [Int] {
        let unit = quarter * 4 / tempo.unit
        if let groups { return groups.map { $0 * unit } }
        if tempo.unit >= 8, tempo.beats % 3 == 0 { return Array(repeating: 3 * unit, count: tempo.beats / 3) }
        if tempo.unit == 8 {
            // Twos, and a three at the end if they do not add up.
            let twos = tempo.beats / 2
            return tempo.beats % 2 == 0 ? Array(repeating: 2 * unit, count: twos) : tempo.beats < 3 ? [unit] : Array(repeating: 2 * unit, count: twos - 1) + [3 * unit]
        }
        if tempo.unit == 16 { return stride(from: 0, to: tempo.beats, by: 4).map { min(4, tempo.beats - $0) * unit } }
        return Array(repeating: unit, count: tempo.beats)
    }

    // MARK: - Notes

    struct Played: Equatable { var start, end: Double; let pitch: Int }

    private static func part(_ track: Project.Track, _ notes: [Played], _ bars: [Bar], _ starts: [Double]) -> Part {
        if track.instrument?.isDrums ?? false { return Part(name: track.name, staves: [Staff(clef: .drums, bars: written(notes, bars, starts, isDrums: true))]) }
        let pitches = notes.map(\.pitch).sorted()
        guard let lowest = pitches.first, let highest = pitches.last else { return Part(name: track.name, program: track.instrument?.likeGeneralMidi, staves: [Staff(clef: .treble, bars: written([], bars, starts))]) }
        let middle = pitches[pitches.count / 2]
        // Both hands of a piano: far apart, on both sides of the middle C.
        if lowest < 53, highest > 67, highest - lowest > 24, pitches.count(where: { $0 < 60 }) * 8 > pitches.count, pitches.count(where: { $0 >= 60 }) * 8 > pitches.count {
            let (high, low) = hands(notes)
            return Part(name: track.name, program: track.instrument?.likeGeneralMidi, staves: [Staff(clef: .treble, bars: written(high, bars, starts)), Staff(clef: .bass, bars: written(low, bars, starts))])
        }
        // A bass is written an octave above what it plays.
        let clef: Clef = middle < 43 ? .bassLow : middle < 53 ? .bass : middle < 60 && lowest >= 40 ? .trebleLow : .treble
        return Part(name: track.name, program: track.instrument?.likeGeneralMidi, staves: [Staff(clef: clef, bars: written(notes, bars, starts))])
    }

    /// Chords stay in one hand if it can reach them.
    private static func hands(_ notes: [Played]) -> (high: [Played], low: [Played]) {
        var high: [Played] = [], low: [Played] = [], index = 0
        while index < notes.count {
            var end = index
            while end < notes.count, notes[end].start - notes[index].start < 0.06 { end += 1 }
            let chord = notes[index..<end].sorted { $0.pitch < $1.pitch }
            let isTogether = chord.last!.pitch - chord[0].pitch <= 12, middle = chord.map(\.pitch).reduce(0, +) / chord.count
            for note in chord {
                if isTogether ? middle >= 60 : note.pitch >= 60 { high.append(note) } else { low.append(note) }
            }
            index = end
        }
        return (high, low)
    }

    /// The notes of a staff in its bars, with the rests between them.
    private static func written(_ notes: [Played], _ bars: [Bar], _ starts: [Double], isDrums: Bool = false) -> [[Event]] {
        // The grid: a triplet or sixteenths, for each quarter of a bar.
        var offsets = [0]
        for bar in bars { offsets.append(offsets.last! + bar.length) }
        let whole = offsets.last!
        var triplets: Set<Int> = [] // where such a quarter begins
        var pieces: [(start: Int, length: Int)] = [], canBeTriplet: Set<Int> = []
        for (index, bar) in bars.enumerated() {
            for at in stride(from: 0, to: bar.length, by: quarter) {
                pieces.append((offsets[index] + at, min(quarter, bar.length - at)))
                if bar.tempo.unit <= 4 { canBeTriplet.insert(offsets[index] + at) }
            }
        }
        func bar(at quarter: Double) -> Int { max(0, min(bars.count - 1, (starts.lastIndex { $0 <= quarter + 1e-6 } ?? 0))) }
        func exact(_ time: Double) -> Double {
            let index = bar(at: time)
            return Double(offsets[index]) + (time - starts[index]) * Double(quarter)
        }
        let begins = notes.map { exact($0.start) }
        var note = 0
        for piece in pieces where canBeTriplet.contains(piece.start) {
            while note < begins.count, begins[note] < Double(piece.start) - 1 { note += 1 }
            var next = note, straight = 0.0, three = 0.0, isBetween = false
            while next < begins.count, begins[next] < Double(piece.start + quarter) - 1 {
                let at = begins[next] - Double(piece.start)
                straight += pow(at - (at / 3).rounded() * 3, 2)
                three += pow(at - (at / 4).rounded() * 4, 2)
                if (3...9).contains(at) { isBetween = true }
                next += 1
            }
            // In 6/8 and the like threes need no triplet.
            if isBetween, three < straight * 0.4 { triplets.insert(piece.start) }
        }
        let places = Dictionary(uniqueKeysWithValues: pieces.map { ($0.start, $0.length) }), sorted = pieces.map(\.start)
        func piece(_ time: Double) -> Int {
            var (low, high) = (0, sorted.count)
            while high - low > 1 {
                let middle = (low + high) / 2
                if Double(sorted[middle]) <= time + 1e-6 { low = middle } else { high = middle }
            }
            return sorted[low]
        }
        func snapped(_ time: Double) -> Int {
            let begin = piece(max(0, time)), step = triplets.contains(begin) ? 4.0 : 3.0
            return min(begin + (places[begin] ?? quarter), begin + Int((((time - Double(begin)) / step).rounded()) * step))
        }
        // What begins together is one chord.
        var events: [(start: Int, end: Int, pitches: [Int])] = []
        for (index, note) in notes.enumerated() {
            // After the last bar that is written.
            guard begins[index] < Double(whole) else { continue }
            // At least as long as one step of its quarter.
            var start = snapped(begins[index])
            if start >= whole { start = whole - (triplets.contains(sorted[sorted.count - 1]) ? 4 : 3) }
            let end = max(snapped(exact(note.end)), start + (triplets.contains(piece(Double(start))) ? 4 : 3))
            if let last = events.last, last.start == start {
                if !last.pitches.contains(note.pitch) { events[events.count - 1].pitches.append(note.pitch) }
                events[events.count - 1].end = max(last.end, end)
            } else if start >= (events.last?.start ?? 0) {
                events.append((start, end, [note.pitch]))
            }
        }
        for index in events.indices {
            let next = index + 1 < events.count ? events[index + 1].start : whole
            // Drums have no length, and nobody writes a short breath as a rest.
            let gap = next - events[index].end, own = events[index].end - events[index].start
            let beat = events[index].start / quarter * quarter + quarter
            if isDrums { events[index].end = min(next, max(beat, events[index].start + 3)) } else if gap < 0 || gap <= 3 || gap * 2 < own && gap < quarter { events[index].end = next }
            events[index].end = min(events[index].end, next)
            events[index].pitches.sort()
        }
        // Into bars, with rests between them.
        var result: [[Event]] = [], at = 0
        for (index, bar) in bars.enumerated() {
            let from = offsets[index], to = offsets[index + 1]
            var line: [Event] = [], time = from
            func add(_ start: Int, _ end: Int, _ pitches: [Int], held: Bool, goesOn: Bool) {
                guard end > start else { return }
                let pieces = split(start - from, end - from, bar, isRest: pitches.isEmpty) { triplets.contains($0 + from) }
                for (place, piece) in pieces.enumerated() {
                    line.append(Event(start: piece.start, length: piece.length, pitches: pitches, isHeld: !pitches.isEmpty && (held || place > 0),
                                      goesOn: !pitches.isEmpty && (goesOn || place < pieces.count - 1), isTriplet: piece.isTriplet))
                }
            }
            while at < events.count, events[at].end <= from { at += 1 }
            var next = at
            while next < events.count, events[next].start < to {
                let event = events[next], begin = max(from, event.start), end = min(to, event.end)
                add(time, begin, [], held: false, goesOn: false)
                add(begin, end, event.pitches, held: event.start < from, goesOn: event.end > to)
                time = end
                next += 1
            }
            if line.isEmpty { line = [Event(start: 0, length: bar.length, pitches: [])] } else { add(time, to, [], held: false, goesOn: false) }
            result.append(line)
        }
        return result
    }

    /// A length in pieces that there are signs for, so that the beats can be
    /// seen.
    private static func split(_ start: Int, _ end: Int, _ bar: Bar, isRest: Bool, isTriplet: (Int) -> Bool) -> [(start: Int, length: Int, isTriplet: Bool)] {
        var pieces: [(start: Int, length: Int, isTriplet: Bool)] = [], at = start
        var edges = [0]
        for beat in bar.beats { edges.append(edges.last! + beat) }
        let isSimple = bar.tempo.unit <= 4
        while at < end {
            let quarterStart = at / quarter * quarter
            if isTriplet(quarterStart) {
                // A whole quarter in it is an ordinary one.
                let to = min(end, quarterStart + quarter), left = to - at
                let length = left == quarter ? quarter : [8, 4].first { $0 <= left } ?? left
                pieces.append((at, length, left != quarter))
                at += length
                continue
            }
            let beat = edges.last { $0 <= at } ?? 0, edge = edges.first { $0 > at } ?? bar.length
            // Not into a quarter with triplets.
            var limit = end, look = quarterStart + quarter
            while look < limit {
                if isTriplet(look) { limit = look }
                look += quarter
            }
            let left = limit - at, length: Int
            let signs = isRest ? [48, 24, 12, 6, 3] : [48, 36, 24, 18, 12, 9, 6, 3]
            if at == beat {
                // From a beat on to another, or a dotted note.
                length = signs.first { sign in
                    sign <= left && (edges.contains(at + sign) || at + sign < edge || !isRest && isSimple && sign == 18) && (!isRest || at % sign == 0 || !isSimple)
                } ?? min(3, left)
            } else {
                let half = bar.length / 2
                // Off the beat over the next one, but not over the middle of the bar.
                let isSyncope = !isRest && isSimple && left == 12 && (at - beat) == 6 && (at + 12 <= half || at >= half || bar.beats.count % 2 == 1)
                length = isSyncope ? 12 : signs.first { $0 <= min(left, edge - at) && (!isRest || at % $0 == 0) } ?? min(3, left)
            }
            pieces.append((at, length, false))
            at += length
        }
        return pieces
    }

    // MARK: - Words

    /// Each word goes to the note that begins when it is sung.
    private static func sung(_ words: [(text: String, quarter: Double)], on staff: Staff, _ starts: [Double]) -> Staff {
        var staff = staff, places: [(bar: Int, event: Int, time: Double)] = []
        for (bar, events) in staff.bars.enumerated() {
            for (index, event) in events.enumerated() where !event.isRest && !event.isHeld {
                places.append((bar, index, starts[bar] + Double(event.start) / Double(quarter)))
            }
        }
        var next = 0
        for word in words {
            while next + 1 < places.count, abs(places[next + 1].time - word.quarter) <= abs(places[next].time - word.quarter) { next += 1 }
            guard next < places.count else { break }
            guard abs(places[next].time - word.quarter) < 1 else { continue }
            let (bar, event) = (places[next].bar, places[next].event)
            staff.bars[bar][event].word = word.text
            next += 1
        }
        return staff
    }
}
