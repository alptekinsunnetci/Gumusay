// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Sheet music that another program wrote as MusicXML: its notes as they are
/// played, with all repeats, and what stands above and below them.
public struct ScoreFile: Sendable {
    /// The parts, the tempo and the sections.
    public private(set) var midi: MidiFile
    public private(set) var key: Key?
    /// If the signature is that of a makam.
    public private(set) var intonation: Intonation?
    /// Times are in quarter notes.
    var chords: [(time: Double, chord: Chord)] = []
    var words: [(time: Double, end: Double, text: String)] = []

    public struct Unreadable: Error {}

    public init(_ data: Data) throws {
        guard let root = ParsedXML.read(data), root.name == "score-partwise" else { throw Unreadable() }
        let parts = root.all("part").map { $0.all("measure") }, about = root["part-list"]?.all("score-part") ?? []
        guard let first = parts.first(where: { !$0.isEmpty }) else { throw Unreadable() }
        let order = Self.order(first)
        var lines = parts.enumerated().map { index, _ in Line(about.indices.contains(index) ? about[index] : nil) }

        // Every part has to say how long a measure is.
        var start = 0.0, tempo = Tempo(), bar = 0, barStart = 0.0, isFirst = true
        var changes: [TempoChange] = [], marks: [MidiFile.Mark] = [], times: [Int: Int] = [:]
        for place in order {
            times[place, default: 0] += 1
            var length = 0.0, asked: (bpm: Double?, beats: Int?, unit: Int?) = (nil, nil, nil)
            for index in lines.indices where parts[index].indices.contains(place) {
                let read = lines[index].read(parts[index][place], time: times[place]!)
                length = max(length, read.length)
                asked = (asked.bpm ?? read.bpm, asked.beats ?? read.beats, asked.unit ?? read.unit)
                if index == 0 || marks.isEmpty { marks += read.marks.map { MidiFile.Mark(time: start, name: $0) } }
            }
            var new = tempo
            if let bpm = asked.bpm { new.bpm = bpm }
            if let beats = asked.beats, let unit = asked.unit { new = Tempo(bpm: new.bpm, beats: beats, unit: unit) }
            let full = new.bar / new.quarter
            if isFirst {
                tempo = new
                // A song that begins before the first beat.
                if length > 0, length < full - 0.01, order.count > 1 {
                    start = full - length
                    marks = marks.map { MidiFile.Mark(time: 0, name: $0.name) }
                }
            } else if new != tempo {
                let old = tempo.bar / tempo.quarter
                let bars = max(0, Int(((start - barStart) / old).rounded()))
                bar += bars
                barStart += Double(bars) * old
                if bar == 0 { changes = [] } else { changes.removeAll { $0.bar == bar }; changes.append(TempoChange(bar: bar, tempo: new)) }
                tempo = new
            }
            if isFirst || changes.isEmpty && bar == 0 { firstTempo = tempo }
            isFirst = false
            for index in lines.indices { lines[index].put(at: start) }
            start += length
            if start > 100_000 { throw Unreadable() }
        }
        midi = MidiFile(parts: lines.compactMap(\.part), tempo: firstTempo, tempoChanges: changes, marks: marks)
        guard !midi.parts.isEmpty else { throw Unreadable() }

        let melody = lines.first { !$0.notes.isEmpty && !$0.isDrums }, last = melody?.notes.max { $0.end < $1.end }
        if let melody, let signature = melody.signature {
            // The same signs can belong to makams that end elsewhere.
            let signs = Set(signature.map { "\(WrittenPitch.steps[$0.key])\($0.value > 0 ? "+" : "")\($0.value)" })
            let makams = Makam.all.filter { Set($0.signature.split(separator: " ").map(String.init)) == signs }
            if let last, let makam = makams.first(where: { ((last.pitch - melody.up) % 12 + 12) % 12 == $0.written }) { intonation = Intonation(makam, tonic: makam.written + melody.up) }
        } else if let melody, let fifths = melody.fifths {
            let major = ((fifths * 7 + melody.up) % 12 + 12) % 12, minor = (major + 9) % 12
            key = melody.isMinor ?? (last.map { $0.pitch % 12 == minor } ?? false) ? Key(note: minor, minor: true) : Key(note: major, minor: false)
        }
        chords = lines.first { !$0.chords.isEmpty }?.chords ?? []
        words = lines.first { !$0.words.isEmpty }?.words ?? []
    }

    private var firstTempo = Tempo()

    // MARK: - The order of the measures

    /// Where the measures lead, as somebody would play them.
    static func order(_ measures: [ParsedXML]) -> [Int] {
        struct Signs {
            var begins = false, times = 0, segno = false, coda = false, toCoda = false, fromStart = false, fromSegno = false, fine = false
            var endings: Set<Int>?
        }
        var signs: [Signs] = [], ending: Set<Int>?
        for measure in measures {
            var sign = Signs()
            for line in measure.all("barline") {
                if let new = line["ending"], new.attributes["type"] == "start" {
                    ending = Set((new.attributes["number"] ?? "1").split { !$0.isNumber }.compactMap { Int($0) })
                }
                if line["segno"] != nil { sign.segno = true }
                if line["coda"] != nil { sign.coda = true }
            }
            sign.endings = ending
            for line in measure.all("barline") {
                if let type = line["ending"]?.attributes["type"], type != "start" { ending = nil }
                if let turn = line["repeat"] {
                    if turn.attributes["direction"] == "forward" { sign.begins = true } else { sign.times = max(2, turn.number("times").map { Int(min($0, 20)) } ?? 2) }
                }
            }
            for sound in measure.all("sound") + measure.all("direction").compactMap({ $0["sound"] }) {
                if sound.attributes["segno"] != nil { sign.segno = true }
                if sound.attributes["coda"] != nil { sign.coda = true }
                if sound.attributes["tocoda"] != nil { sign.toCoda = true }
                if sound.attributes["dacapo"] == "yes" { sign.fromStart = true }
                if sound.attributes["dalsegno"] != nil { sign.fromSegno = true }
                if sound.attributes["fine"] != nil { sign.fine = true }
            }
            signs.append(sign)
        }
        func isLastEnding(_ place: Int) -> Bool {
            guard let own = signs[place].endings else { return true }
            let next = signs[place...].first { $0.endings != own }
            return next?.endings == nil
        }
        var order: [Int] = [], place = 0, begin = 0, round = 1, hasJumped = false
        while signs.indices.contains(place), order.count < 5000 {
            let sign = signs[place]
            if sign.begins, begin != place { (begin, round) = (place, 1) }
            if let endings = sign.endings, hasJumped ? !isLastEnding(place) : !endings.contains(round) {
                place += 1
                continue
            }
            order.append(place)
            if hasJumped, sign.fine { break }
            if hasJumped, sign.toCoda, let coda = signs.indices.first(where: { signs[$0].coda && $0 > place }) {
                place = coda
                continue
            }
            if sign.times > 0 {
                let most = max(sign.times, (signs[begin...].prefix { $0.endings == nil }.count + begin < signs.count ? sign.endings?.max() ?? 0 : 0))
                if !hasJumped, round < most || sign.endings != nil {
                    round += 1
                    place = begin
                    // Unless there is no ending for another round.
                    if sign.endings == nil || signs[begin...].contains(where: { $0.endings?.contains(round) ?? false }) { continue }
                    place = order.last!
                }
                (begin, round) = (place + 1, 1)
            } else if sign.endings != nil, place + 1 < signs.count, signs[place + 1].endings == nil {
                (begin, round) = (place + 1, 1)
            }
            if !hasJumped, sign.fromStart || sign.fromSegno {
                hasJumped = true
                place = sign.fromStart ? 0 : signs.firstIndex(where: \.segno) ?? 0
                continue
            }
            place += 1
        }
        return order
    }

    // MARK: - A part

    /// What a measure says about the whole song.
    private struct Read {
        var length = 0.0
        var bpm: Double?
        var beats, unit: Int?
        var marks: [String] = []
    }

    private struct Line {
        private let name: String
        private var program: Int?
        private(set) var isDrums = false
        /// The keys of the instruments of a kit.
        private var drums: [String: Int] = [:]
        private var divisions = 1.0, loud = 80
        /// How far what is heard is above what is written.
        private(set) var up = 0
        private(set) var fifths: Int?
        private(set) var isMinor: Bool?
        /// Commas of the letters, if they are not those of an ordinary key.
        private(set) var signature: [Int: Int]?

        private(set) var notes: [Note] = []
        private(set) var chords: [(time: Double, chord: Chord)] = []
        private(set) var words: [(time: Double, end: Double, text: String)] = []
        /// Those of the measure that is being read.
        private var newNotes: [(note: Note, isHeld: Bool, goesOn: Bool)] = []
        private var newChords: [(time: Double, chord: Chord)] = []
        private var newWords: [(time: Double, end: Double, text: String, begins: Bool)] = []
        /// Where notes that go on are, by their pitch.
        private var open: [Int: Int] = [:]
        private var wordGoesOn = false

        init(_ about: ParsedXML?) {
            name = (about?["part-name"]?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            for instrument in about?.all("midi-instrument") ?? [] {
                if instrument["midi-channel"]?.value == 10 { isDrums = true }
                if let value = instrument["midi-program"]?.value { program = program ?? min(127, max(0, Int(value) - 1)) }
                if let id = instrument.attributes["id"], let key = instrument["midi-unpitched"]?.value { drums[id] = min(127, max(0, Int(key) - 1)) }
            }
        }

        var part: MidiFile.Part? {
            notes.isEmpty ? nil : MidiFile.Part(name: name, program: isDrums ? nil : program, isDrums: isDrums, notes: notes.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) })
        }

        mutating func read(_ measure: ParsedXML, time: Int) -> Read {
            var read = Read(), at = 0.0, before = 0.0, signs: [Int: Int] = [:]
            (newNotes, newChords, newWords) = ([], [], [])
            for element in measure.children {
                let length = max(0, element["duration"]?.value ?? 0) / divisions
                switch element.name {
                case "attributes": attributes(element, &read)
                case "backup": at = max(0, at - length)
                case "forward": at += length
                case "sound":
                    if let bpm = element.number("tempo"), bpm > 0 { read.bpm = read.bpm ?? bpm }
                case "direction": direction(element, &read)
                case "harmony":
                    if let chord = Self.chord(element, up: up) { newChords.append((max(0, at + (element["offset"]?.value ?? 0) / divisions), chord)) }
                case "note":
                    guard element["grace"] == nil, element["cue"] == nil else { continue }
                    let start = element["chord"] != nil ? before : at
                    if element["chord"] == nil { (before, at) = (at, at + length) }
                    guard element["rest"] == nil, length > 0, let pitch = pitch(element, &signs) else { continue }
                    let ties = Set(element.all("tie").compactMap { $0.attributes["type"] })
                    let velocity = element.number("dynamics").map { Int((0.9 * $0).rounded()) } ?? loud
                    newNotes.append((Note(start: start, length: length, pitch: pitch, velocity: velocity), ties.contains("stop"), ties.contains("start")))
                    if element["chord"] == nil { sing(element, start, start + length, time) }
                default: break
                }
                read.length = max(read.length, at)
            }
            return read
        }

        /// What was read last goes to where its measure is in the song.
        mutating func put(at start: Double) {
            for (note, isHeld, goesOn) in newNotes {
                var index = notes.count
                if isHeld, let known = open[note.pitch], abs(notes[known].end - start - note.start) < 0.02 {
                    index = known
                    notes[known].length += note.length
                } else {
                    notes.append(Note(start: start + note.start, length: note.length, pitch: note.pitch, velocity: note.velocity))
                }
                open[note.pitch] = goesOn ? index : nil
            }
            chords += newChords.map { (start + $0.time, $0.chord) }
            for word in newWords {
                if word.begins || words.isEmpty { words.append((start + word.time, start + word.end, word.text)) } else {
                    words[words.count - 1].text += word.text
                    words[words.count - 1].end = start + word.end
                }
            }
            (newNotes, newChords, newWords) = ([], [], [])
        }

        private mutating func attributes(_ element: ParsedXML, _ read: inout Read) {
            if let value = element["divisions"]?.value, value > 0 { divisions = value }
            if element["clef"]?["sign"]?.text == "percussion" { isDrums = true }
            if let transpose = element["transpose"] { up = Int((transpose["chromatic"]?.value ?? 0) + 12 * (transpose["octave-change"]?.value ?? 0)) }
            if let time = element["time"], let unit = time["beat-type"]?.value, let beats = time["beats"]?.text {
                // Also "2+2+2+3".
                (read.beats, read.unit) = (beats.split { !$0.isNumber }.compactMap { Int($0) }.reduce(0) { $0 + min($1, 99) }, Int(unit))
            }
            guard fifths == nil, signature == nil, let key = element["key"] else { return }
            if let value = key["fifths"]?.value {
                fifths = Int(min(max(value, -7), 7))
                isMinor = key["mode"].map { ["minor", "aeolian"].contains($0.text) }
            } else {
                var signs: [Int: Int] = [:], step: Int?
                for child in key.children {
                    if child.name == "key-step" { step = WrittenPitch.steps.firstIndex(of: child.text) }
                    if child.name == "key-alter", let step { signs[step] = Int(((child.value ?? 0) * 53 / 12).rounded()) }
                    if child.name == "key-accidental", let step, let commas = MakamWriting.commas(child.text) { signs[step] = commas }
                }
                signature = signs
            }
        }

        private mutating func direction(_ element: ParsedXML, _ read: inout Read) {
            if let bpm = element["sound"]?.number("tempo"), bpm > 0 { read.bpm = read.bpm ?? bpm }
            for type in element.all("direction-type") {
                read.marks += type.all("rehearsal").map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                if let sign = type["dynamics"]?.children.first?.name { loud = ["ppp": 30, "pp": 42, "p": 55, "mp": 68, "mf": 80, "f": 95, "ff": 110, "fff": 120][sign] ?? loud }
                if let beats = type["metronome"], let count = beats["per-minute"]?.value, count > 0 {
                    let units: [String: Double] = ["whole": 4, "half": 2, "quarter": 1, "eighth": 0.5, "16th": 0.25], unit = units[beats["beat-unit"]?.text ?? ""] ?? 1
                    read.bpm = read.bpm ?? count * unit * (beats["beat-unit-dot"] != nil ? 1.5 : 1)
                }
            }
        }

        private func pitch(_ element: ParsedXML, _ signs: inout [Int: Int]) -> Int? {
            if let place = element["unpitched"] ?? (isDrums && element["pitch"] == nil ? element : nil) {
                if let id = element["instrument"]?.attributes["id"], let key = drums[id] { return key }
                return Score.drum(step: place["display-step"]?.text ?? "", octave: Int(place["display-octave"]?.value ?? 5), head: element["notehead"]?.text)
            }
            guard let pitch = element["pitch"], let step = WrittenPitch.steps.firstIndex(of: pitch["step"]?.text ?? ""), let octave = pitch["octave"]?.value, (0...9).contains(octave) else { return nil }
            var alter = Int((pitch["alter"]?.value ?? 0).rounded(.toNearestOrEven))
            if let signature {
                // Programs do not agree about how to count commas, but about
                // the signs.
                let place = Int(octave) * 7 + step
                if let sign = element["accidental"].flatMap({ MakamWriting.commas($0.text) }) { signs[place] = sign }
                if let commas = signs[place] ?? signature[step] { alter = Int((Double(commas) * 12 / 53).rounded()) }
            }
            let key = 12 * (Int(octave) + 1) + [0, 2, 4, 5, 7, 9, 11][step] + alter + (isDrums ? 0 : up)
            return (0...127).contains(key) ? key : nil
        }

        private mutating func sing(_ element: ParsedXML, _ start: Double, _ end: Double, _ time: Int) {
            let all = element.all("lyric")
            // The second time the second verse, if there is one.
            guard let lyric = all.first(where: { $0.attributes["number"] == "\(time)" }) ?? all.first, time == 1 || all.count > 1 || all[0].attributes["number"] ?? "1" == "1" else { return }
            let text = lyric.all("text").map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            let kind = lyric["syllabic"]?.text ?? "single"
            newWords.append((start, end, text, !(wordGoesOn && ["middle", "end"].contains(kind))))
            wordGoesOn = ["begin", "middle"].contains(kind)
        }

        private static func chord(_ element: ParsedXML, up: Int) -> Chord? {
            guard let root = element["root"], let step = WrittenPitch.steps.firstIndex(of: root["root-step"]?.text ?? ""), let name = element["kind"]?.text, name != "none" else { return nil }
            let kind: Chord.Kind = switch name {
            case "minor", "minor-sixth", "major-minor": .minor
            case "dominant", "dominant-ninth", "dominant-11th", "dominant-13th": .seventh
            case "minor-seventh", "minor-ninth", "minor-11th", "minor-13th": .minorSeventh
            case "major-seventh", "major-ninth", "major-11th", "major-13th": .majorSeventh
            case "suspended-fourth": .suspended
            case "suspended-second": .second
            case "diminished", "diminished-seventh": .diminished
            case "half-diminished": .halfDiminished
            case "augmented", "augmented-seventh": .augmented
            default: .major
            }
            return Chord(root: [0, 2, 4, 5, 7, 9, 11][step] + Int((root["root-alter"]?.value ?? 0).rounded()) + up, kind: kind)
        }
    }
}

extension ParsedXML {
    func all(_ name: String) -> [ParsedXML] { children.filter { $0.name == name } }
    /// The number between its tags.
    var value: Double? { Double(text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { abs($0) < 1e6 ? $0 : nil } }
}

extension Project {
    /// Adds a track for each part. A project without tracks also takes what
    /// else is in the file.
    public mutating func add(_ score: ScoreFile, name: String, instrument: (MidiFile.Part) -> Effect) {
        let isNew = tracks.isEmpty
        add(score.midi, name: name, instrument: instrument)
        guard isNew else { return }
        if let key = score.key { self.key = key }
        if let makam = score.intonation { intonation = makam }
        let map = tempoMap
        for (time, chord) in score.chords { setChord(chord, at: map.seconds(at: time)) }
        var line: [HeardLyrics.Word] = [], lines: [[HeardLyrics.Word]] = []
        for word in score.words {
            let new = HeardLyrics.Word(text: word.text, start: map.seconds(at: word.time), end: map.seconds(at: word.end))
            // A line ends where nobody sings.
            if let last = line.last, new.start - last.end > 0.9 * tempo.quarter {
                lines.append(line)
                line = []
            }
            line.append(new)
        }
        if !line.isEmpty { lines.append(line) }
        if !lines.isEmpty { setLyrics(HeardLyrics(language: "", lines: lines), in: 0..<max(length, lines.last!.last!.end) + 1) }
    }
}
