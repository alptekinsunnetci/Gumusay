// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Chords as people write them down for each other: "Am | F G | C | %". A bar
/// of its own for each when there are no lines, and % is the bar before again.
public struct ChordLine: Equatable, Sendable {
    /// The chords of each bar, at least one.
    public let bars: [[Chord]]

    public init(bars: [[Chord]]) { self.bars = bars.filter { !$0.isEmpty } }

    /// nil if something in it is not a chord, or there is none.
    public init?(_ text: String) {
        guard Self.unknown(in: text) == nil else { return nil }
        let text = text.replacingOccurrences(of: "\n", with: "|")
        let parts = text.contains("|") ? text.split(separator: "|").map(Self.words) : Self.words(text[...]).map { [$0] }
        var bars: [[Chord]] = []
        for part in parts where !part.isEmpty {
            if part == ["%"] {
                guard let last = bars.last else { return nil }
                bars.append(last)
            } else {
                bars.append(part.compactMap(Chord.init))
            }
        }
        guard !bars.isEmpty, bars.count <= Self.longest, bars.allSatisfy({ !$0.isEmpty }) else { return nil }
        self.bars = bars
    }

    static let longest = 64

    /// The first word that is not a chord.
    public static func unknown(in text: String) -> String? {
        text.split(whereSeparator: { $0 == "|" || $0.isNewline }).lazy.flatMap(words).first { $0 != "%" && Chord($0) == nil }
    }

    private static func words(_ text: Substring) -> [String] { text.split { $0.isWhitespace || $0 == "," }.map(String.init) }

    public func text(in key: Key?) -> String { bars.map { $0.map { $0.name(in: key) }.joined(separator: " ") }.joined(separator: " | ") }

    public func transposed(by semitones: Int) -> ChordLine { ChordLine(bars: bars.map { $0.map { $0.transposed(by: semitones) } }) }
}

/// Chords that many songs have, in any key.
public struct ChordProgression: Equatable, Identifiable, Sendable {
    public let id: String
    public let minor: Bool
    /// For a name that musicians know, such as "Blues"; else its steps say it.
    public let title: String?
    /// In C or C minor.
    private let line: ChordLine

    private init(_ id: String, minor: Bool = false, title: String? = nil, _ line: String) {
        (self.id, self.minor, self.title, self.line) = (id, minor, title, ChordLine(line)!)
    }

    public func line(in key: Key) -> ChordLine { line.transposed(by: key.note) }

    /// "I – V – vi – IV".
    public var steps: String {
        let names = minor ? ["I", "♭II", "II", "III", "♮III", "IV", "♯IV", "V", "VI", "♮VI", "VII", "♮VII"]
            : ["I", "♭II", "II", "♭III", "III", "IV", "♯IV", "V", "♭VI", "VI", "♭VII", "VII"]
        return line.bars.map { bar in
            bar.map { chord in
                let name = names[chord.root]
                switch chord.kind {
                case .major: return name
                case .minor: return name.lowercased()
                case .seventh: return name + "7"
                case .minorSeventh: return name.lowercased() + "7"
                case .majorSeventh: return name + "maj7"
                case .diminished: return name.lowercased() + "°"
                case .halfDiminished: return name.lowercased() + "ø"
                case .augmented: return name + "+"
                case .suspended, .second: return name + chord.kind.rawValue
                }
            }.joined(separator: " ")
        }.joined(separator: " – ")
    }

    public static var all: [ChordProgression] { [
        ChordProgression("four", "C | G | Am | F"),
        ChordProgression("fifties", "C | Am | F | G"),
        ChordProgression("sixth-first", "Am | F | C | G"),
        ChordProgression("three", "C | F | G | C"),
        ChordProgression("three-turn", "C | F | Am | G"),
        ChordProgression("mixolydian", "C | Bb | F | C"),
        ChordProgression("canon", title: L("Kanon (Pachelbel)"), "C | G | Am | Em | F | C | F | G"),
        ChordProgression("two-five", title: L("Caz (II–V–I)"), "Dm7 | G7 | Cmaj7 | Cmaj7"),
        ChordProgression("turnaround", title: L("Caz (dönüş)"), "Cmaj7 Am7 | Dm7 G7"),
        ChordProgression("blues", title: L("Blues, 12 ölçü"), "C7 | F7 | C7 | C7 | F7 | F7 | C7 | C7 | G7 | F7 | C7 | G7"),
        ChordProgression("minor-six", minor: true, "Cm | Ab | Eb | Bb"),
        ChordProgression("minor-down", minor: true, title: L("Endülüs (iniş)"), "Cm | Bb | Ab | G"),
        ChordProgression("minor-three", minor: true, "Cm | Fm | G7 | Cm"),
        ChordProgression("minor-seven", minor: true, "Cm | Fm | Bb | Eb"),
        ChordProgression("minor-back", minor: true, "Cm | Bb | Ab | Bb"),
        ChordProgression("minor-long", minor: true, title: L("Türk pop"), "Cm | Cm | Fm | Fm | Bb | Eb | G7 | Cm"),
        ChordProgression("minor-two-five", minor: true, title: L("Caz (minör II–V–I)"), "Dm7b5 | G7 | Cm7 | Cm7"),
        ChordProgression("minor-blues", minor: true, title: L("Minör blues, 12 ölçü"), "Cm7 | Fm7 | Cm7 | Cm7 | Fm7 | Fm7 | Cm7 | Cm7 | Ab7 | G7 | Cm7 | G7"),
    ] }
}

/// What a player of the band does.
public enum BandRole: String, CaseIterable, Identifiable, Sendable {
    case drums, bass, chords, arpeggio, pad

    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .drums: L("Davul")
        case .bass: L("Bas")
        case .chords: L("Akorlar")
        case .arpeggio: L("Arpej")
        case .pad: L("Zemin")
        }
    }

    /// The fader until the instrument was heard, in dB.
    var volume: Double {
        switch self {
        case .drums: -6
        case .bass: -7
        case .chords: -11
        case .arpeggio: -13
        case .pad: -17
        }
    }

    /// How loud it is in the band, in LUFS: the drums and the bass carry the
    /// song, and together they do not clip.
    var loudness: Double {
        switch self {
        case .drums: -22
        case .bass: -25
        case .chords: -27
        case .arpeggio: -30
        case .pad: -31
        }
    }

    /// The fader for an instrument that is heard like this without it. Those of
    /// macOS are up to 20 dB quieter than our own.
    public func volume(for sound: TrackSound) -> Double {
        sound.isSilent ? volume : min(6, max(-30, ((loudness - sound.loudness) * 2).rounded() / 2))
    }

    var pan: Double { self == .chords ? -0.2 : self == .arpeggio ? 0.25 : 0 }
}

/// How a band accompanies: a rhythm for the drums, and what the others play to
/// it. Their bars are written with a sign for each step of the rhythm.
///
/// The bass: `1` the root, `3`, `5`, `6` and `8` above it, `a` a step that
/// leads to the next root. The chords: `X` loud, `x` normal, `o` soft. An
/// arpeggio: the notes of the chord from `1` on, from the lowest. All of them:
/// `-` what sounds goes on, `.` nothing.
public struct BandStyle: Equatable, Identifiable, Sendable {
    public struct Part: Equatable, Sendable {
        public let role: BandRole
        /// The first of these that there is plays it.
        public let plugins: [String]
        let bars: [String]
    }

    public let rhythm: Rhythm
    /// How fast it usually is.
    public let bpm: Double
    /// Without the drums.
    let parts: [Part]
    public var id: String { rhythm.id }
    public var name: String { rhythm.name }
    public var roles: [BandRole] { BandRole.allCases.filter { role in role == .drums || parts.contains { $0.role == role } } }

    public func plugins(for role: BandRole) -> [String] {
        role == .drums ? [rhythm.kit.plugin] : parts.first { $0.role == role }?.plugins ?? []
    }

    private init?(_ id: String, bpm: Double, _ parts: Part...) {
        guard let rhythm = Rhythm.all.first(where: { $0.id == id }) else { return nil }
        (self.rhythm, self.bpm, self.parts) = (rhythm, bpm, parts)
    }

    private enum Sound {
        static let electricBass = ["GM:33", "Gumusay:bass"], doubleBass = ["GM:32", "Gumusay:bass"], synthBass = ["Gumusay:bass"], subBass = ["Gumusay:sub-bass"]
        static let piano = ["GM:0", "Gumusay:electric-piano"], electricPiano = ["Gumusay:electric-piano"], organ = ["Gumusay:organ"]
        static let nylon = ["GM:24", "Gumusay:pluck"], steel = ["GM:25", "Gumusay:pluck"], clean = ["GM:27", "Gumusay:pluck"], clavinet = ["GM:7", "Gumusay:electric-piano"]
        static let accordion = ["GM:21", "Gumusay:organ"], kanun = ["GM:15", "Gumusay:pluck"], pluck = ["Gumusay:pluck"], bells = ["Gumusay:bells"]
        static let strings = ["Gumusay:strings"], pad = ["Gumusay:pad"]
    }

    private static func bass(_ plugins: [String], _ bars: String...) -> Part { Part(role: .bass, plugins: plugins, bars: bars) }
    private static func chords(_ plugins: [String], _ bars: String...) -> Part { Part(role: .chords, plugins: plugins, bars: bars) }
    private static func arpeggio(_ plugins: [String], _ bars: String...) -> Part { Part(role: .arpeggio, plugins: plugins, bars: bars) }
    /// Every chord from its beginning to its end.
    private static func pad(_ plugins: [String]) -> Part { Part(role: .pad, plugins: plugins, bars: ["-"]) }

    public static var all: [BandStyle] {
        let popular: [BandStyle?] = [
            BandStyle("pop", bpm: 108, bass(Sound.electricBass, "1-----1-1-----5-", "1-----1-1---5-a-"), chords(Sound.piano, "X---x---x---x-o-"),
                      arpeggio(Sound.clean, "1-2-3-2-4-3-2-3-"), pad(Sound.strings)),
            BandStyle("ballad", bpm: 72, bass(Sound.electricBass, "1---------5-1---", "1---------5---a-"), chords(Sound.electricPiano, "x-------o-------"),
                      arpeggio(Sound.piano, "1-2-3-4-3-2-3-2-"), pad(Sound.strings)),
            BandStyle("rock", bpm: 126, bass(Sound.electricBass, "1.1.1.1.1.1.1.1.", "1.1.1.1.1.1.5.a."), chords(Sound.clean, "X-----x-X-x-x-x-"), pad(Sound.organ)),
            BandStyle("funk", bpm: 104, bass(Sound.electricBass, "1..1..8...1.5.8.", "1..1..8...5.6.a."), chords(Sound.clavinet, "..x...xo..x..x.."), pad(Sound.organ)),
            BandStyle("disco", bpm: 118, bass(Sound.electricBass, "1.8.1.8.1.8.1.8."), chords(Sound.electricPiano, "..x...x...x...x."),
                      arpeggio(Sound.pluck, "1.2.3.4.3.2.3.4."), pad(Sound.strings)),
        ]
        let electronic: [BandStyle?] = [
            BandStyle("house", bpm: 124, bass(Sound.synthBass, "..1...1...1...1."), chords(Sound.organ, "X..x..x...x..x.."), arpeggio(Sound.pluck, "1..2..3..4..3.2."), pad(Sound.pad)),
            BandStyle("hip-hop", bpm: 90, bass(Sound.subBass, "1------1--1-----", "1------1--5---a-"), chords(Sound.electricPiano, "x---------o-----"),
                      arpeggio(Sound.bells, "1...3...2...3..."), pad(Sound.pad)),
            BandStyle("trap", bpm: 140, bass(Sound.subBass, "1-------------1-----5-----------"), arpeggio(Sound.bells, "1-------3-------2-------3---4---"), pad(Sound.pad)),
            BandStyle("lofi", bpm: 78, bass(Sound.subBass, "1-------5---1---", "1-------5---a---"), chords(Sound.electricPiano, "x-----o---x-----"),
                      arpeggio(Sound.bells, "....4.......3..."), pad(Sound.pad)),
        ]
        let others: [BandStyle?] = [
            BandStyle("reggae", bpm: 76, bass(Sound.electricBass, "1---..3-5---..3-", "1---..5-8---5-3-"), chords(Sound.organ, "....X.......X..."), pad(Sound.pad)),
            BandStyle("bossa-nova", bpm: 128, bass(Sound.doubleBass, "1-----5-5-----1-", "1-----5-5-----a-"), chords(Sound.nylon, "x--x--x---x--x--", "--x---x--x----x-"),
                      pad(Sound.strings)),
            BandStyle("jazz", bpm: 140, bass(Sound.doubleBass, "1--3--5--a--", "1--5--3--a--"), chords(Sound.piano, "x-..-x-.....", ".....o-..x-.")),
            BandStyle("shuffle", bpm: 104, bass(Sound.electricBass, "1--3--5--6--", "8--6--5--3--"), chords(Sound.organ, "..x..x..x..x"), arpeggio(Sound.clean, "1.12.23.32.1")),
            BandStyle("waltz", bpm: 150, bass(Sound.doubleBass, "1-----------", "5-----------"), chords(Sound.accordion, "....x-..x-.."), arpeggio(Sound.piano, "1-2-3-4-3-2-"),
                      pad(Sound.strings)),
            BandStyle("six-eight", bpm: 84, bass(Sound.electricBass, "1-----5-----", "1-----5---a-"), chords(Sound.steel, "X---o-x---o-"), arpeggio(Sound.piano, "1-2-3-4-3-2-"),
                      pad(Sound.strings)),
        ]
        // The bass plays with the düms and the chords with the teks.
        let turkish: [BandStyle?] = [
            BandStyle("duyek", bpm: 98, bass(Sound.electricBass, "1-----5-1-----5-", "1-----5-1---5-a-"), chords(Sound.nylon, "..X-..x-....X-x-"),
                      arpeggio(Sound.kanun, "1.2.3.4.3.2.3.2."), pad(Sound.strings)),
            BandStyle("sofyan", bpm: 84, bass(Sound.electricBass, "1-------5-------", "1-------5---a---"), chords(Sound.nylon, "x-..o-..X-..o-.."),
                      arpeggio(Sound.kanun, "1.2.3.4.3.2.3.2."), pad(Sound.strings)),
            BandStyle("beledi", bpm: 100, bass(Sound.electricBass, "1.1-....5---....", "1.1-....5---a---"), chords(Sound.accordion, "......X-....X-.."), pad(Sound.strings)),
            BandStyle("semai", bpm: 110, bass(Sound.electricBass, "1-----------", "5-----------"), chords(Sound.nylon, "....x-..x-.."), arpeggio(Sound.kanun, "1.2.3.4.3.2."),
                      pad(Sound.strings)),
            BandStyle("yuruk-semai", bpm: 120, bass(Sound.electricBass, "1-----5-----"), chords(Sound.nylon, "..x-x-..x-.."), arpeggio(Sound.kanun, "1.2.3.4.3.2."),
                      pad(Sound.strings)),
            BandStyle("turk-aksagi", bpm: 110, bass(Sound.electricBass, "1---5-----"), chords(Sound.nylon, "....X-..x-"), arpeggio(Sound.kanun, "1.2.3.4.2."), pad(Sound.strings)),
            BandStyle("devr-i-hindi", bpm: 120, bass(Sound.electricBass, "1-----5-------", "1-----5-----a-"), chords(Sound.nylon, "..x-x-....X-x-"),
                      arpeggio(Sound.kanun, "1.2.3.4.3.2.3."), pad(Sound.strings)),
            BandStyle("aksak", bpm: 130, bass(Sound.electricBass, "1-------5---------", "1-------5-------a-"), chords(Sound.accordion, "....X-......X-..x-"),
                      arpeggio(Sound.kanun, "1.2.3.2.4.3.2.3.2."), pad(Sound.strings)),
            BandStyle("aksak-semai", bpm: 84, bass(Sound.electricBass, "1---------5---------"), chords(Sound.nylon, "....x-........X-..x-"),
                      arpeggio(Sound.kanun, "1.2.3.4.3.2.3.4.3.2."), pad(Sound.strings)),
        ]
        return (popular + electronic + others + turkish).compactMap(\.self)
    }

    // MARK: - Playing

    /// A chord and where it is, in quarter notes from the beginning of the clip.
    struct Place: Equatable { let chord: Chord; let start, end: Double }

    /// The notes of a player over chords. `last` is where the clip ends, which
    /// begins at `origin` in the song.
    func notes(of role: BandRole, over places: [Place], _ map: TempoMap, origin: Double, last: Double, key: Key?) -> [Note] {
        if role == .drums { return rhythm.notes(map, origin: origin, first: 0, last: last) }
        guard let part = parts.first(where: { $0.role == role }), !places.isEmpty else { return [] }
        let grid = BeatGrid(map, origin: origin, first: 0, last: last, step: rhythm.step, swing: rhythm.swing)
        var before: [Int] = []
        let hands = places.map { place in
            before = Project.hand(for: place.chord, after: before)
            return before
        }
        var notes: [Note] = [], sounding: [Note] = [], bar = -1, place = 0, current: Int?
        func end(_ time: Double) {
            notes += sounding.map { note in
                var note = note
                note.length = max(Note.shortest, time - note.start)
                return note
            }
            sounding = []
        }
        for (index, cell) in grid.cells.enumerated() {
            if cell.bar != nil || bar < 0 { bar += 1 }
            let time = grid.time(of: index)
            // A chord that comes a hair after a step is meant to be on it.
            while place + 1 < places.count, places[place].end <= cell.start + rhythm.step.length / 2 || places[place + 1].start <= cell.start + rhythm.step.length / 2 { place += 1 }
            let isHere = places[place].start <= cell.start + rhythm.step.length / 2 && cell.start < places[place].end - 1e-6
            let isNew = isHere && current != place
            var sign: Character
            if rhythm.fits(map.part(atQuarter: origin + cell.start + 1e-6).tempo), role != .pad {
                let line = part.bars[bar % part.bars.count]
                sign = line[line.index(line.startIndex, offsetBy: cell.index)]
            } else {
                // Where the rhythm is another one, only what is certain.
                sign = cell.index == 0 && role != .pad ? (role == .chords ? "x" : "1") : "-"
            }
            if !isHere {
                current = nil
                end(time)
                continue
            }
            if isNew {
                current = place
                // What went on from the last chord does not fit this one.
                if sign == "-" { sign = role == .bass || role == .arpeggio ? "1" : role == .pad ? "p" : "x" }
                if role == .bass, sign != "." { sign = "1" }
            }
            guard sign != "-" else { continue }
            end(time)
            guard sign != "." else { continue }
            let chord = places[place].chord, hand = hands[place]
            func note(_ pitch: Int, _ velocity: Int) -> Note { Note(start: time, length: rhythm.step.length, pitch: pitch, velocity: velocity) }
            switch role {
            case .bass:
                let root = Self.root(of: chord), next = Self.next(after: place, places, at: cell.start, barEnd: Self.barEnd(grid, index))
                sounding = [note(Self.pitch(sign, root: root, chord, next: next, key: key), cell.isBeat ? 100 : 86)]
            case .chords:
                sounding = hand.map { note($0, sign == "X" ? 98 : sign == "x" ? 82 : 58) }
            case .arpeggio:
                let step = max(0, (sign.wholeNumberValue ?? 1) - 1)
                sounding = [note(hand[step % hand.count] + 12 * (1 + step / hand.count), cell.isBeat ? 84 : 70)]
            case .pad:
                sounding = hand.map { note($0, 70) }
            case .drums: break
            }
        }
        end(min(last, places[place].end))
        return notes.filter { $0.start < last }.map { note in
            var note = note
            note.length = min(note.length, last - note.start)
            return note
        }
    }

    /// From the E of a bass guitar on.
    private static func root(of chord: Chord) -> Int { 28 + (chord.root + 8) % 12 }

    private static func barEnd(_ grid: BeatGrid, _ index: Int) -> Double {
        grid.cells[(index + 1)...].first { $0.index == 0 }?.start ?? .infinity
    }

    /// The root of the chord where the next bar begins, or of the next chord if
    /// it comes before; nil if there is none.
    private static func next(after place: Int, _ places: [Place], at time: Double, barEnd: Double) -> Int? {
        guard place + 1 < places.count, places[place + 1].start < barEnd + 0.1 else { return nil }
        return root(of: places[place + 1].chord)
    }

    private static func pitch(_ sign: Character, root: Int, _ chord: Chord, next: Int?, key: Key?) -> Int {
        let tones = chord.kind.notes
        switch sign {
        case "3": return root + tones[1]
        case "5": return root + tones[2]
        case "6": return root + 9
        case "8": return root + 12
        case "a":
            guard let next, next != root else { return root + tones[2] }
            // From the side that it comes from, in the key if there is a way.
            let side = next > root ? -1 : 1
            let ways = [next + side, next + 2 * side].filter { $0 != root }
            return ways.first { way in key.map { $0.nearest(to: way) == way } ?? false } ?? ways[0]
        default: return root
        }
    }
}

extension Project {
    /// What the band is to play.
    public struct BandWish: Equatable, Sendable {
        public var style: BandStyle
        public var roles: Set<BandRole>
        /// nil: the chords that the song has.
        public var line: ChordLine?
        public var repeats: Int
        /// Where it begins, in seconds; only for chords of its own.
        public var start: Double
        /// For the names of the chords and the ways of the bass.
        public var key: Key?

        public init(style: BandStyle, roles: Set<BandRole>? = nil, line: ChordLine? = nil, repeats: Int = 2, start: Double = 0, key: Key? = nil) {
            (self.style, self.roles, self.line, self.repeats, self.start, self.key) = (style, roles ?? Set(style.roles), line, repeats, start, key)
        }
    }

    /// The first seconds of a player without its fader, to hear how loud the
    /// instrument is.
    public func tasting(_ player: UUID, seconds: Double = 8) -> Project {
        var project = beforeFader(player)
        for row in project.tracks.indices {
            guard project.tracks[row].id == player, var clip = project.tracks[row].clips.first else { project.tracks[row].clips = []; continue }
            (clip.start, clip.length) = (0, min(clip.length, seconds))
            project.tracks[row].clips = [clip]
        }
        return project
    }

    /// The styles for a time in the song: any for one that has nothing yet.
    public func bandStyles(at time: Double) -> [BandStyle] {
        let tempo = tempo(at: time)
        return clips.isEmpty ? BandStyle.all : BandStyle.all.filter { $0.rhythm.fits(tempo) }
    }

    /// Adds a track for every player, and the chords if they are new. A song
    /// that has nothing yet takes the signature, and the tempo unless it has
    /// one of its own. `instrument` says what plays a part. Players that were
    /// there before, in `old`, keep their tracks if the instrument is the same.
    /// Returns the tracks; none if there are no chords.
    @discardableResult
    public mutating func addBand(_ wish: BandWish, keeping old: [BandRole: Track] = [:], instrument: (BandRole, [String]) -> Effect) -> [BandRole: Track] {
        let style = wish.style
        if clips.isEmpty, tempoChanges.isEmpty {
            let bpm = tempo.bpm == Tempo().bpm ? style.bpm : tempo.bpm
            setTempo(Tempo(bpm: bpm, beats: style.rhythm.beats, unit: style.rhythm.unit))
        }
        let map = tempoMap, part: Range<Double>
        if let line = wish.line {
            let first = map.bar(at: max(0, wish.start)), count = line.bars.count * max(1, wish.repeats)
            part = map.start(ofBar: first)..<map.start(ofBar: first + count)
            setChords((0..<count).flatMap { index -> [HeardChord] in
                let bar = line.bars[index % line.bars.count], start = map.start(ofBar: first + index), tempo = map.tempo(at: start)
                return bar.enumerated().map { place, chord in
                    HeardChord(time: start + Double(place * tempo.beats / bar.count) * tempo.beat, chord: chord)
                }
            }, in: part)
        } else {
            let spans = chordSpans
            guard let first = spans.first, let last = spans.last else { return [:] }
            part = map.barStart(at: first.start)..<map.barEnd(at: last.end)
        }
        if key == nil { key = wish.key }
        countLike(style.rhythm)
        let origin = map.quarters(at: part.lowerBound), last = map.quarters(at: part.upperBound) - origin
        let places = chordSpans.filter { $0.end > part.lowerBound + 0.01 && $0.start < part.upperBound - 0.01 }.map {
            BandStyle.Place(chord: $0.chord, start: map.quarters(at: $0.start) - origin, end: min(last, map.quarters(at: $0.end) - origin))
        }
        // The last chord goes on to the end, however short the song was.
        let whole = places.enumerated().map { index, place in
            index == places.count - 1 && wish.line != nil ? BandStyle.Place(chord: place.chord, start: place.start, end: last) : place
        }
        var players: [BandRole: Track] = [:]
        for role in style.roles where wish.roles.contains(role) {
            let notes = style.notes(of: role, over: whole, map, origin: origin, last: last, key: wish.key ?? key)
            guard !notes.isEmpty else { continue }
            let wanted = instrument(role, style.plugins(for: role))
            let known = old[role].flatMap { $0.instrument?.plugin == wanted.plugin ? $0 : nil }
            var track = known ?? Track(name: role.name)
            if known == nil {
                (track.volume, track.pan) = (role.volume, role.pan)
                track.instrument = wanted
            }
            track.clips = [Clip(id: known?.clips.first?.id ?? UUID(), notes: notes, start: part.lowerBound, length: part.upperBound - part.lowerBound)]
            tracks.append(track)
            players[role] = track
        }
        return players
    }
}
