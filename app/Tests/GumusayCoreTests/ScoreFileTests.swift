// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class ScoreFileTests: XCTestCase {
    private func file(_ measures: [String], about: String = "") throws -> ScoreFile {
        let bars = measures.enumerated().map { "<measure number=\"\($0 + 1)\">\($1)</measure>" }.joined()
        return try ScoreFile(Data("""
            <?xml version="1.0"?><score-partwise><part-list><score-part id="P1"><part-name>Ney</part-name>\(about)</score-part></part-list><part id="P1">\(bars)</part></score-partwise>
            """.utf8))
    }

    private let begin = "<attributes><divisions>2</divisions><time><beats>2</beats><beat-type>4</beat-type></time></attributes>"
    private func note(_ step: String, _ octave: Int = 4, _ length: Int = 4, _ more: String = "") -> String {
        "<note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>\(length)</duration>\(more)</note>"
    }

    private func pitches(_ file: ScoreFile) -> [Int] { file.midi.parts[0].notes.map(\.pitch) }

    /// What Gümüşay writes it can read.
    func testBothWays() throws {
        var song = Project()
        song.setTempo(Tempo(bpm: 96))
        song.key = Key(note: 4, minor: true)
        func add(_ name: String, _ plugin: String, _ notes: [(Double, Double, Int)]) {
            let id = song.addTrack(name: name, instrument: Project.Effect(plugin: plugin, name: name)), row = song.tracks.firstIndex { $0.id == id }!
            song.tracks[row].clips = [Project.Clip(notes: notes.map { Note(start: $0.0, length: $0.1, pitch: $0.2) }, start: 0, length: 12 * song.tempo.quarter)]
        }
        let third = 1.0 / 3
        add("Vokal", "Gumusay:pad", [(0, 1, 64), (1, third, 66), (1 + third, third, 67), (1 + 2 * third, third, 69), (2, 3.5, 71), (5.5, 0.5, 63), (8, 4, 64)])
        add("Piyano", "GM:0", [(0, 4, 40), (0, 4, 47), (0, 4, 64), (0, 4, 67), (0, 4, 71), (4, 8, 45), (4, 8, 76)])
        add("Davul", "Gumusay:drums", [(0, 0.5, 36), (0, 0.5, 42), (0.5, 0.5, 42), (1, 0.5, 38), (1.5, 0.5, 46), (2, 0.5, 49), (3, 0.5, 51)])
        for (name, quarter) in [("Em", 0.0), ("Am7", 4), ("B7", 6)] { song.setChord(Chord(name)!, at: quarter * song.tempo.quarter) }
        song.addSection("Kıta", at: 0)
        song.addSection("Nakarat", at: 8 * song.tempo.quarter)
        song.setLyrics(HeardLyrics(language: "tr", lines: [[.init(text: " uzun", start: 0, end: 0.5), .init(text: " yol", start: 1.25, end: 2)]]), in: 0..<9)
        for reader in [Score.Reader.concert, .bFlat, .eFlat] {
            let read = try ScoreFile(Data(Score(song, tracks: song.tracks.map(\.id), for: reader).musicXML.utf8))
            XCTAssertEqual(read.midi.parts.map(\.name), ["Vokal", "Piyano", "Davul"])
            for (part, track) in zip(read.midi.parts, song.tracks) {
                let notes = track.clips[0].notes.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
                XCTAssertEqual(part.notes.map(\.pitch), notes.map(\.pitch))
                for (a, b) in zip(part.notes, notes) {
                    XCTAssertEqual(a.start, b.start, accuracy: 0.001)
                    if !track.isDrums { XCTAssertEqual(a.length, b.length, accuracy: 0.001) }
                }
            }
            XCTAssertEqual(read.midi.tempo, Tempo(bpm: 96))
            XCTAssertEqual(read.midi.marks, [.init(time: 0, name: "Kıta"), .init(time: 8, name: "Nakarat")])
            XCTAssertEqual(read.key, song.key)
            XCTAssertEqual(read.midi.parts[2].isDrums, true)
            XCTAssertEqual(read.midi.parts.map(\.program), [89, 0, nil])

            var new = Project()
            new.add(read, name: "x") { Project.Effect(plugin: $0.isDrums ? "Gumusay:drums" : "Gumusay:pad", name: "") }
            XCTAssertEqual(new.chords.map(\.chord), song.chords.map(\.chord))
            XCTAssertEqual(new.chords.map(\.start), song.chords.map(\.start))
            XCTAssertEqual(new.lyrics.flatMap(\.words).map(\.text), ["uzun", "yol"])
            XCTAssertEqual(new.sections.map(\.name), ["Kıta", "Nakarat"])
        }
    }

    func testMakamsBothWays() throws {
        for makam in Makam.all {
            for tonic in [2, makam.written] {
                var song = Project()
                song.intonation = Intonation(makam, tonic: tonic)
                let scale = song.intonation!.scale(from: 5), notes = scale + scale.reversed()
                let id = song.addTrack(name: "Ud", instrument: Project.Effect(plugin: "Gumusay:pluck", name: "Ud"))
                song.tracks[song.tracks.firstIndex { $0.id == id }!].clips = [Project.Clip(notes: notes.enumerated().map { Note(start: Double($0) / 2, length: 0.5, pitch: $1) }, start: 0, length: 30)]
                let read = try ScoreFile(Data(Score(song, tracks: [id], for: .makam).musicXML.utf8))
                XCTAssertEqual(pitches(read), notes, makam.name)
                XCTAssertEqual(read.intonation, song.intonation, makam.name)
            }
        }
    }

    func testRepeats() throws {
        let forward = "<barline location=\"left\"><repeat direction=\"forward\"/></barline>", back = "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
        func ending(_ number: String, _ type: String, _ more: String = "") -> String { "<barline location=\"\(type == "start" ? "left" : "right")\"><ending number=\"\(number)\" type=\"\(type)\"/>\(more)</barline>" }
        let turn = "<repeat direction=\"backward\"/>"
        // C ‖: D E :‖ F
        XCTAssertEqual(pitches(try file([begin + note("C"), forward + note("D"), note("E") + back, note("F")])), [60, 62, 64, 62, 64, 65])
        // From the beginning, if no sign says where.
        XCTAssertEqual(pitches(try file([begin + note("C"), note("D") + back, note("E"), note("F") + back])), [60, 62, 60, 62, 64, 65, 64, 65])
        // Two endings, and after them another part.
        XCTAssertEqual(pitches(try file([begin + forward + note("C"), ending("1", "start") + note("D") + ending("1", "stop", turn), ending("2", "start") + note("E") + ending("2", "stop"),
                                         note("F"), note("G") + back])), [60, 62, 60, 64, 65, 67, 65, 67])
        // Three rounds.
        XCTAssertEqual(pitches(try file([begin + forward + note("C"), ending("1,2", "start") + note("D") + ending("1,2", "stop", turn), ending("3", "start") + note("E") + ending("3", "discontinue")])),
                       [60, 62, 60, 62, 60, 64])
        // D. C. al fine, D. S. al coda.
        XCTAssertEqual(pitches(try file([begin + note("C"), note("D") + "<direction><sound fine=\"yes\"/></direction>", note("E") + "<sound dacapo=\"yes\"/>"])), [60, 62, 64, 60, 62])
        XCTAssertEqual(pitches(try file([begin + note("C"), "<direction><sound segno=\"s\"/></direction>" + note("D") + "<direction><sound tocoda=\"c\"/></direction>",
                                         note("E") + "<direction><sound dalsegno=\"s\"/></direction>", "<direction><sound coda=\"c\"/></direction>" + note("F")])), [60, 62, 64, 62, 65])
    }

    func testTimesAndWords() throws {
        let change = "<attributes><time><beats>2+2+2+3</beats><beat-type>8</beat-type></time></attributes><direction><direction-type><metronome><beat-unit>quarter</beat-unit><beat-unit-dot/><per-minute>60</per-minute></metronome></direction-type></direction>"
        func lyric(_ kind: String, _ text: String, _ verse: Int = 1) -> String { "<lyric number=\"\(verse)\"><syllabic>\(kind)</syllabic><text>\(text)</text></lyric>" }
        // It begins with an upbeat of a quarter.
        let score = try file([
            begin + "<direction><sound tempo=\"100\"/></direction>" + note("C", 4, 2, lyric("begin", "gel")),
            note("D", 4, 2, lyric("end", "di")) + note("E", 4, 2, "<tie type=\"start\"/>" + lyric("single", "bak")),
            note("E", 4, 4, "<tie type=\"stop\"/>"),
            change + note("F", 4, 9),
        ])
        XCTAssertEqual(score.midi.parts[0].notes.map(\.start), [1, 2, 3, 6])
        XCTAssertEqual(score.midi.parts[0].notes.map(\.length), [1, 1, 3, 4.5])
        XCTAssertEqual(score.midi.tempo, Tempo(bpm: 100, beats: 2, unit: 4))
        XCTAssertEqual(score.midi.tempoChanges, [TempoChange(bar: 3, tempo: Tempo(bpm: 90, beats: 9, unit: 8))])
        XCTAssertEqual(score.words.map(\.text), ["geldi", "bak"])
        XCTAssertEqual(score.words.map(\.time), [1, 3])
        // The second verse comes the second time.
        let verses = try file([begin + note("C", 4, 4, lyric("single", "bir") + lyric("single", "iki", 2)) + "<barline><repeat direction=\"backward\"/></barline>"])
        XCTAssertEqual(verses.words.map(\.text), ["bir", "iki"])
    }

    func testOtherVoicesAndDrums() throws {
        let two = try file([begin + note("C", 5, 4) + "<backup><duration>4</duration></backup><forward><duration>2</duration></forward>" + note("E", 3, 2) + "<note><chord/><pitch><step>G</step><alter>1</alter><octave>3</octave></pitch><duration>2</duration></note><note><grace/><pitch><step>A</step><octave>3</octave></pitch></note>"])
        XCTAssertEqual(two.midi.parts[0].notes.map(\.pitch), [72, 52, 56])
        XCTAssertEqual(two.midi.parts[0].notes.map(\.start), [0, 1, 1])
        let kit = "<score-instrument id=\"P1-I39\"><instrument-name>Snare</instrument-name></score-instrument><midi-instrument id=\"P1-I39\"><midi-channel>10</midi-channel><midi-unpitched>39</midi-unpitched></midi-instrument>"
        let drums = try file([begin + "<note><unpitched><display-step>C</display-step><display-octave>5</display-octave></unpitched><duration>2</duration><instrument id=\"P1-I39\"/></note>"], about: kit)
        XCTAssertTrue(drums.midi.parts[0].isDrums)
        XCTAssertEqual(pitches(drums), [38])
    }

    func testWhatIsNoScore() {
        for text in ["", "<score-partwise/>", "<html></html>", "<score-partwise><part-list/><part id=\"P1\"><measure/></part></score-partwise>"] {
            XCTAssertThrowsError(try ScoreFile(Data(text.utf8)), text)
        }
        // Signs that lead round in a circle come to an end.
        XCTAssertNoThrow(try file([begin + note("C") + "<barline><repeat direction=\"backward\" times=\"99999\"/></barline>"]))
    }

    /// Scores of others, if a directory is given: SymbTr has the makam in the
    /// names of its files.
    func testCollection() throws {
        guard let directory = ProcessInfo.processInfo.environment["SCORES_IN"] else { throw XCTSkip() }
        var right = 0, wrong: [String] = [], all = 0
        for file in try FileManager.default.contentsOfDirectory(atPath: directory).sorted() where file.hasSuffix(".xml") {
            all += 1
            do {
                let score = try ScoreFile(Data(contentsOf: URL(fileURLWithPath: directory + "/" + file)))
                let makam = String(file.prefix { $0 != "-" })
                if score.intonation?.makam?.id == makam { right += 1 } else { wrong.append("\(file.prefix(50)): \(score.intonation?.makam?.id ?? "-") last \(score.midi.parts[0].notes.last!.pitch)") }
            } catch { wrong.append("\(file): unreadable") }
        }
        print("COLLECTION \(right) of \(all)")
        for line in wrong.prefix(40) { print("COLLECTION", line) }
    }

    func testHugeNumbers() throws {
        let huge = "<attributes><divisions>1</divisions><time><beats>9223372036854775807+1</beats><beat-type>1e300</beat-type></time><transpose><chromatic>1e300</chromatic></transpose></attributes>"
        _ = try? file([huge + "<note dynamics=\"1e300\"><pitch><step>C</step><octave>1e300</octave></pitch><duration>1e300</duration></note>"])
        XCTAssertEqual(pitches(try file([begin + "<note dynamics=\"1e300\"><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration></note>"])), [60])
    }
}
