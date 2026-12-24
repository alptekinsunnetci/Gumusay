// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class ChordTests: XCTestCase {
    private let piano = Project.Effect(plugin: "Gumusay:electric-piano", name: "Piano")

    /// 16 seconds of audio at 120 beats per minute, a bar being 2 seconds.
    private func song(_ chords: [(String, Double)] = [("C", 0), ("Am", 4), ("F", 8), ("G", 10)]) -> Project {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 16))
        for (name, time) in chords { project.setChord(Chord(name)!, at: time) }
        return project
    }

    private func names(_ project: Project) -> [String] { project.chords.map { String(format: "%@ %.4g", $0.chord?.name() ?? "-", $0.start) } }

    func testNames() throws {
        for (text, root, kind) in [("C", 0, Chord.Kind.major), ("f#m", 6, .minor), ("Bb7", 10, .seventh), (" Ebmaj7 ", 3, .majorSeventh), ("Cb", 11, .major),
                                   ("B#", 0, .major), ("G -7", 7, .minorSeventh), ("Dsus", 2, .suspended), ("B°", 11, .diminished), ("H", 11, .major)] {
            XCTAssertEqual(Chord(text), Chord(root: root, kind: kind), text)
        }
        for text in ["", "X", "Cx", "#", "C#mm"] { XCTAssertNil(Chord(text), text) }
        for kind in Chord.Kind.allCases {
            for root in 0..<12 {
                let chord = Chord(root: root, kind: kind)
                XCTAssertEqual(Chord(chord.name()), chord)
                for key in Key.all { XCTAssertEqual(Chord(chord.name(in: key)), chord) }
            }
        }
        // As they are written in E major, F minor and C major.
        let black = Chord(root: 8, kind: .minor)
        XCTAssertEqual(black.name(in: Key(note: 4, minor: false)), "G#m")
        XCTAssertEqual(black.name(in: Key(note: 5, minor: true)), "Abm")
        XCTAssertEqual(Chord(root: 10).name(in: Key(note: 0, minor: false)), "Bb")
        XCTAssertEqual(black.transposed(by: -9).name(), "Bm")
    }

    func testMarks() throws {
        var project = song()
        XCTAssertEqual(names(project), ["C 0", "Am 4", "F 8", "G 10"])
        XCTAssertEqual(project.chordSpans.map(\.end), [4, 8, 10, 16])
        let id = project.setChord(Chord("Dm")!, at: 8.01)
        XCTAssertEqual(names(project), ["C 0", "Am 4", "Dm 8", "G 10"], "instead of the one that is there")
        project.moveChord(id, to: 20)
        XCTAssertEqual(names(project)[2], "Dm 9.95", "not beyond the next one")
        project.moveChord(id, to: 7)
        project.setChord(Chord("Em")!, of: id)
        XCTAssertEqual(project.chordMark(at: 7.5)?.chord?.name(), "Em")
        project.removeChord(project.chords[1].id)
        XCTAssertEqual(names(project), ["C 0", "Em 7", "G 10"])
        XCTAssertFalse(project.isSameSong(as: song()))
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)).chords, project.chords)
        // One of a later version is none here, and the project still opens.
        let text = try XCTUnwrap(String(data: JSONEncoder().encode(project), encoding: .utf8)).replacingOccurrences(of: "\"Em\"", with: "\"E13\"")
        XCTAssertEqual(names(try JSONDecoder().decode(Project.self, from: Data(text.utf8))), ["C 0", "- 7", "G 10"])
        for mark in project.chords { project.removeChord(mark.id) }
        XCTAssertEqual(project.chords, [])
    }

    func testTheyMoveWithTheMusic() {
        var project = song()
        for (name, start) in [("A", 0.0), ("B", 6), ("C", 10)] { project.addSection(name, at: start) }
        var twice = project
        twice.duplicateSection(twice.sections[1].id)
        // B begins within A minor.
        XCTAssertEqual(names(twice), ["C 0", "Am 4", "F 8", "Am 10", "F 12", "G 14"])
        XCTAssertEqual(Set(twice.chords.map(\.id)).count, 6)
        project.cutSection(project.sections[0].id)
        XCTAssertEqual(names(project), ["Am 0", "F 2", "G 4"])
        // The audio, and with it what is played, begins a beat later.
        project = song()
        project.moveAudio(beats: 1)
        XCTAssertEqual(names(project), ["C 0.5", "Am 4.5", "F 8.5", "G 10.5"])
        project = song()
        project.addTrack(name: "Piano", instrument: piano)
        project.setTempo(Tempo(bpm: 60))
        XCTAssertEqual(names(project), ["C 0", "Am 8", "F 16", "G 20"])
    }

    func testWhatWasHeardInAClip() {
        var project = song()
        let clip = project.tracks[0].clips[0].id
        project.setChords([(0.07, "Dm"), (1.96, "G"), (2.03, "E"), (5.2, "E"), (6.3, "A")].map { HeardChord(time: $0.0, chord: Chord($0.1)) }, ofClip: clip)
        XCTAssertEqual(names(project), ["Dm 0", "E 2", "A 6.3"], "on the beats that they are near to")
        // In a part of a song with chords the others stay.
        project = song()
        project.setChords([HeardChord(time: 5, chord: Chord("E")), HeardChord(time: 7, chord: nil)], in: 5..<9)
        XCTAssertEqual(names(project), ["C 0", "Am 4", "E 5", "- 7", "F 9", "G 10"])
        XCTAssertEqual(project.chordSpans.map(\.end), [4, 5, 7, 10, 16])
        // A song at another speed and pitch.
        let heard = HeardSong(tempo: nil, key: nil, chords: [HeardChord(time: 4, chord: Chord("Am")), HeardChord(time: 8, chord: nil)]).stretched(Stretch(speed: 2, pitch: 3))
        XCTAssertEqual(heard.chords, [HeardChord(time: 2, chord: Chord("Cm")), HeardChord(time: 4, chord: nil)])
    }

    func testTheKeyDecidesWhereTheThirdIsMissing() {
        // Fifths alone on A, F, C and G.
        let beats = [9, 5, 0, 7].flatMap { root in
            (0..<4).map { beat in
                var own = ChordFinder.Beat(all: .init(repeating: 0, count: 12), bass: .init(repeating: 0, count: 12), beginsBar: beat == 0)
                (own.all[root], own.all[(root + 7) % 12], own.bass[root]) = (1, 1, 1)
                return own
            }
        }
        func found(_ key: Key?) -> [String] {
            ChordFinder.changes(ChordFinder.chords(of: beats, key: key), at: beats.indices.map(Double.init)).map { $0.chord?.name() ?? "-" }
        }
        XCTAssertEqual(found(Key(note: 0, minor: false)), ["Am", "F", "C", "G"])
        XCTAssertEqual(found(Key(note: 0, minor: true)), ["Am", "Fm", "Cm", "Gm"])
        XCTAssertTrue(Key(note: 9, minor: true).has(Chord("E")!))
        XCTAssertFalse(Key(note: 0, minor: false).has(Chord("E")!))
    }

    func testASongThatFollowsTheProject() throws {
        // At 100 beats per minute a bar has 2.4 seconds; the project has 120.
        var project = song([])
        let clip = project.tracks[0].clips[0].id
        let heard = HeardSong(tempo: HeardTempo(bpm: 100, firstBar: 0.4, isSteady: true), key: nil,
                              chords: [("C", 0.4), ("F", 2.8), ("G", 5.2)].map { HeardChord(time: $0.1, chord: Chord($0.0)) })
        project.fit(clip, bpm: 100, bar: 0.4, semitones: 2)
        project.setChords(heard, ofClip: clip, atSpeed: 1, semitones: 2)
        let first = (project.clip(clip)!.start + 0.4 / 1.2).rounded()
        XCTAssertEqual(names(project), ["D \(Int(first))", "G \(Int(first) + 2)", "A \(Int(first) + 4)"])
    }

    func testFindsThemInNotes() throws {
        var project = song()
        project.removeChords()
        XCTAssertNil(project.addChordTrack(name: "None", instrument: piano))
        let track = project.addTrack(name: "Piano", instrument: piano)
        let clip = try XCTUnwrap(project.addClip(on: track, start: 2, length: 8))
        // C, G over B, A minor in single notes, F; a bar each.
        let chords = [[48, 64, 67], [47, 62, 67], [], [41, 60, 69]]
        var notes = chords.enumerated().flatMap { bar, chord in chord.map { Note(start: Double(4 * bar), length: 4, pitch: $0) } }
        for (index, pitch) in [45, 60, 64, 69].enumerated() { notes.append(Note(start: 8 + Double(index), length: 1, pitch: pitch)) }
        project.setNotes(notes, of: clip)
        XCTAssertTrue(project.findChords(ofNotes: [clip]))
        XCTAssertEqual(names(project), ["C 2", "G 4", "Am 6", "F 8", "- 10"])
        XCTAssertFalse(project.findChords(ofNotes: []))
    }

    func testATrackPlaysThem() throws {
        var project = song([("C", 2), ("Am", 4), ("G7", 8)])
        let track = try XCTUnwrap(project.addChordTrack(name: "Chords", instrument: piano))
        let clip = try XCTUnwrap(project.tracks.first { $0.id == track }?.clips.first)
        XCTAssertEqual([clip.start, clip.length], [2, 14])
        func notes(at start: Double) -> [Int] { clip.notes.filter { $0.start == start }.map(\.pitch) }
        XCTAssertEqual(notes(at: 0), [36, 60, 64, 67])
        XCTAssertEqual(Set(notes(at: 4).map { $0 % 12 }), [9, 0, 4])
        XCTAssertEqual(Set(notes(at: 12).map { $0 % 12 }), [7, 11, 2, 5])
        XCTAssertEqual(clip.notes.filter { $0.start == 4 }.map(\.length), [8, 8, 8, 8])
        // The hand stays near where it was, for every chord.
        var before = Project.hand(for: Chord("C")!, after: [])
        for step in 0..<200 {
            let chord = Chord(root: step * 7, kind: Chord.Kind.allCases[step % 10])
            let hand = Project.hand(for: chord, after: before)
            XCTAssertEqual(Set(hand.map { $0 % 12 }), Set(chord.kind.notes.map { ($0 + chord.root) % 12 }))
            XCTAssertTrue(hand.allSatisfy { (50...76).contains($0) }, "\(hand)")
            before = hand
        }
        // What it plays is what is found in it.
        let written = names(project)
        project.removeChords()
        project.findChords(ofNotes: [clip.id])
        XCTAssertEqual(names(project).prefix(2), written.prefix(2))
    }
}
