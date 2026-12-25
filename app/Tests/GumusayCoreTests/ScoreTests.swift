// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class ScoreTests: XCTestCase {
    private typealias Notes = [(start: Double, length: Double, pitch: Int)]

    private func project(_ tracks: [(name: String, plugin: String, notes: Notes)], tempo: Tempo = Tempo(bpm: 100), key: Key? = nil) -> Project {
        var project = Project()
        project.setTempo(tempo)
        project.key = key
        for track in tracks {
            let id = project.addTrack(name: track.name, instrument: Project.Effect(plugin: track.plugin, name: track.name))
            let end = track.notes.map { $0.start + $0.length }.max() ?? 1
            let notes = track.notes.map { Note(start: $0.start, length: $0.length, pitch: $0.pitch) }
            let row = project.tracks.firstIndex { $0.id == id }!
            project.tracks[row].clips = [Project.Clip(notes: notes, start: 0, length: end * project.tempo.quarter)]
        }
        return project
    }

    private func score(_ notes: Notes, tempo: Tempo = Tempo(bpm: 100), groups: [Int]? = nil, plugin: String = "Gumusay:pad") -> Score {
        var project = project([("a", plugin, notes)], tempo: tempo)
        if let groups { project.setGroups(groups, of: tempo) }
        return Score(project, tracks: project.tracks.map(\.id))
    }

    /// "60:12" is a quarter of C, "r" a rest, "(" held from before, ")" into
    /// the next, "t" a triplet.
    private func text(_ events: [Score.Event]) -> String {
        events.map { event -> String in
            let pitches = event.pitches.isEmpty ? "r" : event.pitches.map(String.init).joined(separator: "+")
            let sign = "\(pitches):\(event.length)\(event.isTriplet ? "t" : "")"
            return "\(event.isHeld ? "(" : "")\(sign)\(event.goesOn ? ")" : "")"
        }.joined(separator: " ")
    }

    private func texts(_ score: Score, _ staff: Int = 0) -> [String] { score.parts[0].staves[staff].bars.map(text) }

    /// What comes after the last bar is not pressed into it.
    func testVeryLongSong() {
        let last = Double(4 * Score.mostBars)
        let bars = texts(score([(0, 4, 60), (last - 4, 4, 62), (last, 4, 64), (last + 100, 4, 65)]))
        XCTAssertEqual(bars.count, Score.mostBars)
        XCTAssertEqual(bars.last, "62:48")
    }

    func testPlainNotes() {
        XCTAssertEqual(texts(score([(0, 1, 60), (1, 1, 62), (2, 2, 64)])), ["60:12 62:12 64:24"])
        // Played a little early, late and short, a chord a little apart.
        XCTAssertEqual(texts(score([(0.02, 0.9, 60), (0.98, 0.85, 62), (2.03, 1.8, 64), (2.05, 1.8, 67)])), ["60:12 62:12 64+67:24"])
        // Eighths, sixteenths, dotted ones.
        XCTAssertEqual(texts(score([(0, 0.5, 60), (0.5, 0.5, 62), (1, 0.25, 64), (1.25, 0.25, 65), (1.5, 0.5, 67), (2, 1.5, 69), (3.5, 0.5, 67)])), ["60:6 62:6 64:3 65:3 67:6 69:18 67:6"])
        // Rests are where beats are, and a whole bar of them is one.
        XCTAssertEqual(texts(score([(1, 1, 60), (8.5, 0.5, 60)])), ["r:12 60:12 r:24", "r:48", "r:6 60:6 r:12 r:24"])
    }

    func testTies() {
        XCTAssertEqual(texts(score([(3, 2, 60), (5, 3, 62)])), ["r:24 r:12 60:12)", "(60:12 62:36"])
        XCTAssertEqual(texts(score([(0, 8, 60)])), ["60:48)", "(60:48"])
        // Off the beat, but the middle of the bar can be seen.
        XCTAssertEqual(texts(score([(0, 0.5, 60), (0.5, 1, 62), (1.5, 1, 64), (2.5, 1.5, 65)])), ["60:6 62:12 64:6) (64:6 65:6) (65:12"])
    }

    func testTriplets() {
        let third = 1.0 / 3
        XCTAssertEqual(texts(score([(0, third, 60), (third, third, 62), (2 * third, third, 64), (1, 1, 65), (2, 0.5, 60), (2.5, 0.5, 62), (3, 2 * third, 64), (3 + 2 * third, third, 65)])),
                       ["60:4t 62:4t 64:4t 65:12 60:6 62:6 64:8t 65:4t"])
        // A swinging quarter is not taken for one because of a single late note.
        XCTAssertEqual(texts(score([(0, 0.5, 60), (0.54, 0.46, 62), (1, 1, 64), (2, 2, 65)])), ["60:6 62:6 64:12 65:24"])
    }

    func testOtherBars() {
        // In 9/8 the groups can be seen, and in 6/8 a beat has three eighths.
        let nine = Tempo(bpm: 120, beats: 9, unit: 8), eighths: Notes = (0..<9).map { (Double($0) / 2, 0.5, 60) }
        let aksak = score(eighths, tempo: nine, groups: [2, 2, 2, 3])
        XCTAssertEqual(aksak.bars[0].beats, [12, 12, 12, 18])
        XCTAssertEqual(texts(aksak), [Array(repeating: "60:6", count: 9).joined(separator: " ")])
        XCTAssertEqual(aksak.musicXML.components(separatedBy: "<beam number=\"1\">begin").count - 1, 4)
        let six = Tempo(bpm: 120, beats: 6, unit: 8)
        XCTAssertEqual(texts(score([(0, 1.5, 60), (1.5, 0.5, 62), (2, 1, 64)], tempo: six)), ["60:18 62:6 64:12"])
        XCTAssertEqual(texts(score([(0, 3, 60)], tempo: Tempo(beats: 3, unit: 4))), ["60:36"])
        XCTAssertEqual(Score.beats(of: Tempo(beats: 7, unit: 8), nil), [12, 12, 18])
        XCTAssertEqual(Score.beats(of: Tempo(beats: 7, unit: 16), nil), [12, 9])
    }

    func testStaves() {
        // Both hands of a piano: an octave below, a melody above.
        let hands = score([(0, 2, 36), (0, 2, 48), (0, 1, 72), (1, 1, 74), (2, 2, 43), (2, 2, 71), (2, 2, 76)])
        XCTAssertEqual(hands.parts[0].staves.map(\.clef), [.treble, .bass])
        XCTAssertEqual(texts(hands), ["72:12 74:12 71+76:24"])
        XCTAssertEqual(texts(hands, 1), ["36+48:24 43:24"])
        XCTAssertEqual(score([(0, 1, 40), (1, 1, 45)]).parts[0].staves.map(\.clef), [.bass])
        XCTAssertEqual(score([(0, 1, 28), (1, 1, 33)]).parts[0].staves.map(\.clef), [.bassLow])
        XCTAssertEqual(score([(0, 1, 52), (1, 1, 57)]).parts[0].staves.map(\.clef), [.trebleLow])
        let drums = score([(0, 0.1, 36), (0, 0.1, 42), (0.5, 0.1, 42), (1, 0.1, 38), (1, 0.1, 42), (1.5, 0.1, 42)], plugin: "Gumusay:drums")
        XCTAssertEqual(drums.parts[0].staves[0].clef, .drums)
        XCTAssertEqual(texts(drums), ["36+42:6 42:6 38+42:6 42:6 r:24"])
    }

    /// Whatever is played, every bar is full.
    func testBarsAreFull() {
        var random = SystemRandomNumberGenerator()
        for tempo in [Tempo(bpm: 93), Tempo(bpm: 140, beats: 3, unit: 4), Tempo(bpm: 120, beats: 9, unit: 8), Tempo(bpm: 150, beats: 7, unit: 8), Tempo(bpm: 80, beats: 5, unit: 4), Tempo(bpm: 120, beats: 7, unit: 16)] {
            for _ in 0..<60 {
                let notes: Notes = (0..<40).map { _ in (.random(in: 0...24, using: &random), .random(in: 0.05...3, using: &random), .random(in: 30...90, using: &random)) }
                let score = score(notes, tempo: tempo)
                for staff in score.parts[0].staves {
                    XCTAssertEqual(staff.bars.count, score.bars.count)
                    var goesOn = false
                    for (events, bar) in zip(staff.bars, score.bars) {
                        var at = 0
                        for event in events {
                            XCTAssertEqual(event.start, at)
                            XCTAssertEqual(event.isHeld, goesOn)
                            let length = event.isTriplet ? event.length * 3 / 2 : event.length
                            XCTAssertTrue([48, 36, 24, 18, 12, 9, 6, 3].contains(length) || event.pitches.isEmpty && event.length == bar.length, "\(length) in \(tempo) \(text(events))")
                            at += event.length
                            goesOn = event.goesOn
                        }
                        XCTAssertEqual(at, bar.length, text(events))
                    }
                    XCTAssertFalse(goesOn)
                }
            }
        }
    }

    func testSpelling() {
        func names(_ note: Int, minor: Bool = false) -> String {
            (60..<72).map { pitch -> String in
                let note = WrittenPitch(pitch, in: Key(note: note, minor: minor))
                return note.name + ["bb", "b", "", "#", "x"][note.alter + 2]
            }.joined(separator: " ")
        }
        XCTAssertEqual(names(0), "C C# D Eb E F F# G G# A Bb B")
        XCTAssertEqual(names(9, minor: true), "C C# D D# E F F# G G# A Bb B")
        XCTAssertEqual(names(0, minor: true), "C Db D Eb E F F# G Ab A Bb B")
        XCTAssertEqual(names(1, minor: true), "B# C# D D# E E# F# G G# A A# B")
        XCTAssertEqual(names(1), "C Db D Eb E F Gb G Ab A Bb Cb")
        // They stay in the octave that is heard.
        XCTAssertEqual(WrittenPitch(60, in: nil).octave, 4)
        XCTAssertEqual(WrittenPitch(71, in: Key(note: 1, minor: false)).octave, 5)
        XCTAssertEqual(WrittenPitch(60, in: Key(note: 1, minor: true)).octave, 3)
        XCTAssertEqual(Key.all.map(\.fifths), [0, -5, 2, -3, 4, -1, 6, 1, -4, 3, -2, 5] + [-3, 4, -1, 6, 1, -4, 3, -2, 5, 0, -5, 2])
        XCTAssertEqual((0..<7).map { WrittenPitch.alter(of: $0, fifths: 2) }, [1, 0, 0, 1, 0, 0, 0]) // F# and C#
        XCTAssertEqual((0..<7).map { WrittenPitch.alter(of: $0, fifths: -2) }, [0, 0, -1, 0, 0, 0, -1]) // Bb and Eb
    }

    func testWordsChordsAndSections() throws {
        var project = project([("Piyano", "Gumusay:pad", [(0, 4, 48)]), ("Vokal", "Gumusay:pad", [(0, 1, 60), (1, 1, 62), (2, 4, 64), (7, 1, 65)])], tempo: Tempo(bpm: 120), key: Key(note: 9, minor: true))
        project.setLyrics(HeardLyrics(language: "tr", lines: [[
            .init(text: " uzun", start: 0.05, end: 0.4), .init(text: " ince", start: 0.52, end: 0.9), .init(text: " <yol>", start: 0.98, end: 1.5), .init(text: " çok", start: 9, end: 9.5),
        ]]), in: 0..<10)
        for (name, time) in [("Am", 0.0), ("Dm7", 1.0), ("F#m7b5", 2.02)] { project.setChord(Chord(name)!, at: time) }
        project.addSection("Kıta", at: 0)
        let tracks = Score.tracks(of: project)
        XCTAssertEqual(tracks.count, 2)
        let score = Score(project, tracks: tracks, title: "Yol & iz")
        XCTAssertEqual(score.parts.map(\.name), ["Piyano", "Vokal"])
        XCTAssertEqual(score.parts[1].staves[0].bars[0].map(\.word), ["uzun", "ince", "<yol>"])
        XCTAssertTrue(score.parts[0].staves[0].bars.joined().allSatisfy { $0.word == nil })
        XCTAssertEqual(score.bars.map { $0.chords.map(\.start) }, [[0, 24], [0]])
        XCTAssertEqual(score.bars.map(\.section), ["Kıta", nil])
        let xml = score.musicXML
        for part in ["<work-title>Yol &amp; iz</work-title>", "<fifths>0</fifths><mode>minor</mode>", "<text>&lt;yol&gt;</text>", "<rehearsal>Kıta</rehearsal>",
                     "<kind text=\"m7\">minor-seventh</kind><offset>24</offset>", "<root-step>F</root-step><root-alter>1</root-alter></root><kind text=\"m7b5\">half-diminished</kind>",
                     "<per-minute>120</per-minute>", "<tie type=\"start\"/>", "<rest measure=\"yes\"/>"] { XCTAssertTrue(xml.contains(part), part) }
        XCTAssertFalse(Score(project, tracks: tracks, withChords: false, withLyrics: false).musicXML.contains("<harmony>"))
        // One of the tracks alone, and none.
        XCTAssertEqual(Score(project, tracks: [tracks[1]]).parts.map(\.name), ["Vokal"])
        XCTAssertTrue(Score(project, tracks: []).parts.isEmpty)
    }

    func testOtherReaders() {
        var song = project([("Klarnet", "Gumusay:pad", [(0, 1, 60), (1, 3, 70)]), ("Davul", "Gumusay:drums", [(0, 0.1, 36)])], key: Key(note: 10, minor: false))
        song.setChord(Chord("Bb")!, at: 0)
        let score = Score(song, tracks: song.tracks.map(\.id), for: .bFlat)
        XCTAssertEqual(texts(score), ["62:12 72:36"])
        XCTAssertEqual(score.parts[1].staves[0].bars[0][0].pitches, [36])
        XCTAssertEqual(score.key, Key(note: 0, minor: false))
        XCTAssertEqual(score.bars[0].chords.map(\.chord), [Chord("C")!])
        XCTAssertEqual(score.musicXML.components(separatedBy: "<transpose><diatonic>-1</diatonic><chromatic>-2</chromatic></transpose>").count, 2)
        XCTAssertFalse(Score(song, tracks: song.tracks.map(\.id)).musicXML.contains("<transpose>"))
    }

    /// The signs of a scale agree with the signature that scores of the makam
    /// have, but for notes that it has in two ways.
    func testMakams() throws {
        let expected = [
            "rast": "G A B-1 C C+4 D E F F+4", "ussak": "A B-1 C D E F G", "huseyni": "A B-1 C D E F F+4 G", "hicaz": "A B-4 C+4 D E F F+4 G", "hicazkar": "G A-4 B-1 C D E-4 F F+4",
            "kurdi": "A B-5 C D E F G", "nihavent": "G A B-5 C D E-5 F F+4", "segah": "B-1 C D E-1 F F+4 G A A+4", "huzzam": "B-1 C D E-4 F+4 G A A+4",
            "saba": "A B-1 C D-4 E-4 E F G", "karcigar": "A B-1 C D E-4 F+4 G", "nikriz": "G A B-4 C C+4 D E F", "mahur": "G A B C D E F+5",
        ]
        for makam in Makam.all {
            let writing = MakamWriting(makam), scale = Intonation(makam, tonic: makam.written)
            func name(_ pitch: Int) -> String {
                let note = writing.written(pitch)
                return note.name + (note.alter == 0 ? "" : String(format: "%+d", note.alter))
            }
            let names = scale.scale(from: 5).dropLast().map(name), all = (60..<72).map(name)
            XCTAssertEqual(names.joined(separator: " "), expected[makam.id])
            for sign in writing.signature { XCTAssertTrue(all.contains(WrittenPitch.steps[sign.step] + String(format: "%+d", sign.commas)), makam.name) }
        }
        // A melody in uşşak whose karar is an E: written with an A, in the staff.
        var song = project([("Ney", "Gumusay:pad", [(0, 1, 76), (1, 1, 78), (2, 1, 79), (3, 1, 77)])], key: Key(note: 4, minor: true))
        song.intonation = Intonation(try XCTUnwrap(Makam.all.first { $0.id == "ussak" }), tonic: 4)
        let score = Score(song, tracks: song.tracks.map(\.id), for: .makam), xml = score.musicXML
        XCTAssertEqual(texts(score), ["69:12 71:12 72:12 70:12"])
        XCTAssertTrue(xml.contains("<key><key-step>B</key-step><key-alter>-0.226</key-alter><key-accidental>quarter-flat</key-accidental></key>"))
        XCTAssertTrue(xml.contains("<step>B</step><alter>-0.226</alter><octave>4</octave></pitch><duration>12</duration><voice>1</voice><type>quarter</type><lyric") || xml.contains("<step>B</step><alter>-0.226</alter><octave>4</octave></pitch><duration>12</duration><voice>1</voice><type>quarter</type></note>"))
        // What is not in the makam gets a sign.
        XCTAssertEqual(xml.components(separatedBy: "<accidental>").count - 1, 1)
        XCTAssertTrue(xml.contains("<chromatic>7</chromatic>"))
        XCTAssertNil(Score(song, tracks: song.tracks.map(\.id)).makam)
    }

    func testNothingToWrite() {
        XCTAssertTrue(Score.tracks(of: Project()).isEmpty)
        XCTAssertEqual(Score(Project(), tracks: []).bars.count, 1)
    }

    /// Files for programs that draw them, if a directory is given.
    func testFiles() throws {
        guard let directory = ProcessInfo.processInfo.environment["SCORE_OUT"] else { throw XCTSkip() }
        func write(_ name: String, _ project: Project, _ title: String) throws {
            try Score(project, tracks: Score.tracks(of: project), title: title).musicXML.write(toFile: directory + "/\(name).musicxml", atomically: true, encoding: .utf8)
        }
        let third = 1.0 / 3
        var melody: Notes = [(0, 1, 69), (1, 0.5, 71), (1.5, 1, 72), (2.5, 1.5, 76)]
        melody += [(4, third, 74), (4 + third, third, 72), (4 + 2 * third, third, 71), (5, 3, 68), (8, 3.5, 69), (11.5, 0.5, 70)]
        melody += [(12, 0.75, 72), (12.75, 0.25, 71), (13, 3, 69)]
        var piano: Notes = [(0, 4, 45), (0, 2, 60), (0, 2, 64), (0, 2, 69), (2, 2, 60), (2, 2, 65), (2, 2, 69), (4, 4, 40), (4, 4, 59), (4, 4, 64), (4, 4, 68)]
        piano += [(8, 8, 33), (8, 8, 45), (8, 4, 60), (8, 4, 64), (8, 4, 69), (12, 4, 64), (12, 4, 69), (12, 4, 72)]
        let bass: Notes = [(0, 0.5, 33), (0.5, 0.5, 33), (1, 0.25, 33), (1.25, 0.5, 40), (1.75, 0.25, 33), (2, 1.5, 41), (3.5, 0.5, 41), (4, 3, 40), (8, 4, 33)]
        var drums: Notes = []
        for bar in 0..<4 {
            let at = Double(bar * 4)
            drums += [(at, 0.1, 36), (at + 1, 0.1, 38), (at + 2, 0.1, 36), (at + 2.5, 0.1, 36), (at + 3, 0.1, 38)]
            for eighth in 0..<8 { drums.append((at + Double(eighth) / 2, 0.1, bar == 0 && eighth == 0 ? 49 : eighth == 7 ? 46 : 42)) }
        }
        var song = project([
            ("Vokal", "Gumusay:pad", melody), ("Piyano", "Gumusay:pad", piano), ("Bas", "Gumusay:bass", bass), ("Davul", "Gumusay:drums", drums),
        ], tempo: Tempo(bpm: 96), key: Key(note: 9, minor: true))
        for (name, quarter) in [("Am", 0.0), ("F", 2), ("E7", 4), ("Am", 8)] { song.setChord(Chord(name)!, at: quarter * song.tempo.quarter) }
        song.addSection("Kıta", at: 0)
        song.setLyrics(HeardLyrics(language: "tr", lines: [zip(["Uzun", "ince", "bir", "yoldayım"], [0.0, 1, 1.5, 2.5]).map { .init(text: " " + $0, start: $1 * 0.625, end: $1 * 0.625 + 0.3) }]), in: 0..<10)
        try write("song", song, "Uzun İnce")
        let nine = Tempo(bpm: 200, beats: 9, unit: 8)
        var aksak = project([("Klarnet", "Gumusay:pad", [(0, 0.5, 69), (0.5, 0.5, 70), (1, 1, 73), (2, 0.5, 74), (2.5, 0.5, 73), (3, 0.5, 70), (3.5, 0.25, 73), (3.75, 0.25, 70), (4, 0.5, 69), (4.5, 1.5, 69), (6, 3, 67)])], tempo: nine, key: Key(note: 2, minor: true))
        aksak.setGroups([2, 2, 2, 3], of: nine)
        try write("aksak", aksak, "Aksak")
        aksak.intonation = Intonation(Makam.all.first { $0.id == "hicaz" }!, tonic: 2)
        try Score(aksak, tracks: Score.tracks(of: aksak), title: "Hicaz", for: .makam).musicXML.write(toFile: directory + "/hicaz.musicxml", atomically: true, encoding: .utf8)
        try Score(aksak, tracks: Score.tracks(of: aksak), title: "Klarnet", for: .bFlat).musicXML.write(toFile: directory + "/klarnet.musicxml", atomically: true, encoding: .utf8)
    }
}
