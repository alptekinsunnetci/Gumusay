// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The notes of the held keys one after the other, in time with the song.
public struct KeyArpeggio: Codable, Equatable, Sendable {
    public enum Pattern: String, Codable, CaseIterable, Sendable {
        /// They just sound.
        case none
        case up, down, upAndDown
        /// All of them, again and again.
        case together
    }

    /// Of quarter notes, with their names.
    public static var steps: [(length: Double, name: String)] {
        [(1, "1/4"), (0.5, "1/8"), (1.0 / 3, L("1/8 üçleme")), (0.25, "1/16"), (1.0 / 6, L("1/16 üçleme")), (0.125, "1/32")]
    }

    public var pattern = Pattern.none
    /// The place of a step in `steps`.
    public var speed = 1 { didSet { speed = min(max(speed, 0), Self.steps.count - 1) } }
    /// They go on after the keys were let go.
    public var holds = false

    public init(pattern: Pattern = .none, speed: Int = 1, holds: Bool = false) { (self.pattern, self.speed, self.holds) = (pattern, min(max(speed, 0), Self.steps.count - 1), holds) }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(pattern: try values.decode(Pattern.self, forKey: .pattern), speed: try values.decode(Int.self, forKey: .speed), holds: try values.decode(Bool.self, forKey: .holds))
    }

    private enum CodingKeys: CodingKey { case pattern, speed, holds }

    public var step: Double { Self.steps[speed].length }
}

/// Playing without wrong notes: the keys of a keyboard play only what fits the
/// song, and one of them can play a whole chord.
public struct EasyKeys: Codable, Equatable, Sendable {
    public enum Notes: String, Codable, CaseIterable, Sendable {
        /// As on every keyboard.
        case all
        /// A key that is not in the key of the song plays its neighbour.
        case key
        /// The white keys play the scale, from its first note on C.
        case white
        /// Only the notes of the chord that sounds at the time.
        case chord
    }

    public enum Chords: String, Codable, CaseIterable, Sendable { case none, fifth, triad, seventh }
    public enum Scale: String, Codable, CaseIterable, Sendable { case song, pentatonic, blues }

    public var notes = Notes.all
    public var scale = Scale.song
    public var chords = Chords.none
    /// The root once more, an octave lower.
    public var bass = false

    public init(notes: Notes = .all, scale: Scale = .song, chords: Chords = .none, bass: Bool = false) {
        (self.notes, self.scale, self.chords, self.bass) = (notes, scale, chords, bass)
    }

    public var isOn: Bool { notes != .all || chords != .none || bass }

    /// More than that at once has no key.
    public static let most = 6

    /// What a song says about its notes.
    public struct Song: Equatable, Sendable {
        public var key: Key?
        public var intonation: Intonation?
        /// The one that sounds now.
        public var chord: Chord?

        public init(key: Key? = nil, intonation: Intonation? = nil, chord: Chord? = nil) { (self.key, self.intonation, self.chord) = (key, intonation, chord) }

        var tonic: Int { intonation?.tonic ?? key?.note ?? 0 }

        /// Seven notes, from the first of them up, so that every other one
        /// makes a chord.
        var steps: [Int] {
            if let makam = intonation?.makam {
                let sometimes = Self.sometimes[makam.id] ?? []
                return makam.commas.filter { !sometimes.contains($0) }.map { Int(((Double($0) * Makam.comma + makam.lift) / 100).rounded()) }
            }
            return key?.minor == true ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11]
        }

        /// Notes of a makam that take the place of another one on the way up or
        /// down, in commas. A scale of seven leaves them out.
        private static let sometimes: [String: Set<Int>] = [
            "rast": [26, 44], "huseyni": [35], "hicaz": [35], "hicazkar": [44], "nihavent": [48], "segah": [27, 49], "huzzam": [49], "saba": [27], "nikriz": [22],
        ]

        /// Those as well.
        var allowed: Set<Int> { intonation?.notes ?? Set(steps.map { (tonic + $0) % 12 }) }
    }

    /// From the first note of the song up. A makam has no other scale.
    private func steps(in song: Song) -> [Int] {
        let minor = song.key?.minor == true
        switch song.intonation == nil ? scale : .song {
        case .song: return song.steps
        case .pentatonic: return minor ? [0, 3, 5, 7, 10] : [0, 2, 4, 7, 9]
        case .blues: return minor ? [0, 3, 5, 6, 7, 10] : [0, 2, 3, 4, 7, 9]
        }
    }

    /// The notes that each of the 128 keys plays, from the lowest up.
    public func map(in song: Song) -> [[Int]] { (0..<128).map { notes(ofKey: $0, in: song) } }

    public func notes(ofKey key: Int, in song: Song) -> [Int] {
        let steps = steps(in: song), ofScale = scale == .song || song.intonation != nil ? song.allowed : Set(steps.map { (song.tonic + $0) % 12 })
        let sounding = notes == .chord ? song.chord : nil
        let chord = sounding.map { chord in Set(chord.kind.notes.map { (chord.root + $0) % 12 }) }
        var root = key
        switch notes {
        case .all: if chords == .triad || chords == .seventh { root = Self.nearest(ofScale, to: key) }
        case .key: root = Self.nearest(ofScale, to: key)
        case .chord: root = Self.nearest(chord ?? ofScale, to: key)
        case .white:
            // A black key plays what the white one below it does. The C in the
            // middle, 60, plays the first note that is nearest to it.
            let white = 7 * (key / 12 - 5) + [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6][key % 12]
            let octave = Int((Double(white) / Double(steps.count)).rounded(.down))
            root = 60 + song.tonic - (song.tonic > 6 ? 12 : 0) + 12 * octave + steps[white - octave * steps.count]
        }
        var played = [root]
        switch chords {
        case .none: break
        case .fifth: played += [root + 7, root + 12]
        case .triad, .seventh:
            let count = chords == .triad ? 3 : 4
            if let chord {
                // The next notes of the chord, whatever its lowest one is.
                while played.count < count { played.append((played.last! + 1...played.last! + 12).first { chord.contains($0 % 12) }!) }
            } else {
                played = Self.stack(on: root, in: song, count: count)
            }
        }
        if bass {
            if let sounding {
                played.insert((played[0] - 16 ..< played[0] - 4).last { ($0 + 24 - sounding.root) % 12 == 0 }!, at: 0)
            } else {
                played.insert(played[0] - 12, at: 0)
            }
        }
        return played.filter { 0...127 ~= $0 }
    }

    /// Every other note of the scale, from one of them up.
    private static func stack(on root: Int, in song: Song, count: Int) -> [Int] {
        let classes = song.steps.map { (song.tonic + $0) % 12 }, root = nearest(Set(classes), to: root)
        guard let place = classes.firstIndex(of: (root % 12 + 12) % 12) else { return [root] }
        var played = [root]
        for index in 1..<count {
            var note = classes[(place + 2 * index) % classes.count]
            // The chord on the fifth note of a minor key leads back to the
            // first one, with a major third.
            if index == 1, place == 4, song.intonation == nil, song.key?.minor == true { note = (note + 1) % 12 }
            played.append(played.last! + 1 + ((note - played.last! - 1) % 12 + 12) % 12)
        }
        return played
    }

    /// Of two the lower one.
    private static func nearest(_ classes: Set<Int>, to pitch: Int) -> Int {
        for distance in 0...6 {
            for near in [pitch - distance, pitch + distance] where classes.contains((near % 12 + 12) % 12) { return near }
        }
        return pitch
    }

    /// What a key plays, for the picture of the keyboard: "C", or "Am" if it
    /// is a chord.
    public func name(ofKey key: Int, in song: Song) -> String {
        var played = notes(ofKey: key, in: song)
        if bass, played.count > 1 { played.removeFirst() }
        guard let root = played.first else { return "" }
        if chords == .triad || chords == .seventh {
            let tones = Set(played.map { $0 % 12 })
            for note in played {
                for kind in Chord.Kind.allCases where Set(kind.notes.map { (note + $0) % 12 }) == tones { return Chord(root: note % 12, kind: kind).name(in: song.key) }
            }
        }
        return Chord(root: root % 12).name(in: song.key) + (chords == .fifth ? "5" : "")
    }
}
