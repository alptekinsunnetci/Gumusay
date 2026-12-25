// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class EasyKeysTests: XCTestCase {
    private let aMinor = EasyKeys.Song(key: Key(note: 9, minor: true)), dMajor = EasyKeys.Song(key: Key(note: 2, minor: false))
    /// The white keys from the C in the middle up.
    private let white = [60, 62, 64, 65, 67, 69, 71, 72]

    func testOnlyNotesOfTheKey() {
        let easy = EasyKeys(notes: .key)
        XCTAssertTrue(easy.isOn)
        XCTAssertFalse(EasyKeys().isOn)
        XCTAssertEqual((60...72).map { easy.notes(ofKey: $0, in: dMajor)[0] }, [59, 61, 62, 62, 64, 64, 66, 67, 67, 69, 69, 71, 71])
        XCTAssertEqual((60...64).map { EasyKeys(notes: .key).notes(ofKey: $0, in: .init())[0] }, [60, 60, 62, 62, 64], "C major if nothing is known")
        XCTAssertEqual(EasyKeys().map(in: dMajor), (0..<128).map { [$0] })
    }

    func testWhiteKeysPlayTheScale() {
        let easy = EasyKeys(notes: .white)
        XCTAssertEqual(white.map { easy.notes(ofKey: $0, in: dMajor)[0] }, [62, 64, 66, 67, 69, 71, 73, 74])
        XCTAssertEqual(white.map { easy.notes(ofKey: $0, in: aMinor)[0] }, [57, 59, 60, 62, 64, 65, 67, 69])
        XCTAssertEqual([59, 48, 61].map { easy.notes(ofKey: $0, in: dMajor)[0] }, [61, 50, 62])
        let five = EasyKeys(notes: .white, scale: .pentatonic)
        XCTAssertEqual(white.map { five.notes(ofKey: $0, in: aMinor)[0] }, [57, 60, 62, 64, 67, 69, 72, 74])
        XCTAssertEqual(five.notes(ofKey: 59, in: aMinor), [55])
    }

    func testChords() {
        let easy = EasyKeys(notes: .white, chords: .triad)
        XCTAssertEqual(easy.notes(ofKey: 60, in: dMajor), [62, 66, 69])
        XCTAssertEqual(white.dropLast().map { easy.name(ofKey: $0, in: dMajor) }, ["D", "Em", "F#m", "G", "A", "Bm", "C#dim"])
        XCTAssertEqual(white.dropLast().map { easy.name(ofKey: $0, in: aMinor) }, ["Am", "Bdim", "C", "Dm", "E", "F", "G"])
        let rich = EasyKeys(notes: .key, chords: .seventh, bass: true)
        XCTAssertEqual(rich.notes(ofKey: 60, in: .init()), [48, 60, 64, 67, 71])
        XCTAssertEqual([60, 62, 67].map { rich.name(ofKey: $0, in: .init()) }, ["Cmaj7", "Dm7", "G7"])
        XCTAssertEqual(EasyKeys(chords: .fifth).notes(ofKey: 41, in: aMinor), [41, 48, 53])
        XCTAssertEqual(EasyKeys(chords: .fifth).name(ofKey: 41, in: aMinor), "F5")
        XCTAssertEqual(EasyKeys(chords: .triad).notes(ofKey: 61, in: .init()), [60, 64, 67], "chords have only notes of the key")
    }

    func testNotesOfTheChordThatSounds() throws {
        var song = aMinor
        song.chord = try XCTUnwrap(Chord("F"))
        let easy = EasyKeys(notes: .chord)
        XCTAssertEqual(white.map { easy.notes(ofKey: $0, in: song)[0] }, [60, 60, 65, 65, 65, 69, 72, 72])
        XCTAssertEqual(EasyKeys(notes: .chord, chords: .triad, bass: true).notes(ofKey: 60, in: song), [53, 60, 65, 69])
        song.chord = nil
        XCTAssertEqual(easy.notes(ofKey: 61, in: song), [60], "else those of the key")
    }

    func testMakams() throws {
        for makam in Makam.all {
            let song = EasyKeys.Song(key: nil, intonation: Intonation(makam, tonic: makam.written))
            XCTAssertEqual(song.steps.count, 7, makam.id)
            XCTAssertEqual(song.steps, song.steps.sorted(), makam.id)
            XCTAssertEqual(song.steps.first, 0, makam.id)
            XCTAssertTrue(song.steps.allSatisfy { song.allowed.contains((song.tonic + $0) % 12) }, makam.id)
        }
        let hicaz = EasyKeys.Song(intonation: Intonation(try XCTUnwrap(Makam.all.first { $0.id == "hicaz" }), tonic: 9))
        XCTAssertEqual(white.map { EasyKeys(notes: .white, scale: .blues).notes(ofKey: $0, in: hicaz)[0] }, [57, 58, 61, 62, 64, 66, 67, 69])
    }

    /// Whatever is chosen: keys that exist, no note twice, and with help on no
    /// note outside.
    func testEveryChoice() throws {
        let songs = [EasyKeys.Song()] + Key.all.flatMap { key in [nil, Chord("Bb7"), Chord("C#dim")].map { EasyKeys.Song(key: key, chord: $0) } }
            + Makam.all.map { EasyKeys.Song(intonation: Intonation($0, tonic: $0.written)) }
        for song in songs {
            for notes in EasyKeys.Notes.allCases {
                for scale in EasyKeys.Scale.allCases {
                    for chords in EasyKeys.Chords.allCases {
                        for bass in [false, true] {
                            let easy = EasyKeys(notes: notes, scale: scale, chords: chords, bass: bass), map = easy.map(in: song)
                            XCTAssertTrue(map.allSatisfy { $0.count <= EasyKeys.most && $0 == Array(Set($0)).sorted() && $0.allSatisfy { 0...127 ~= $0 } })
                            if notes == .key, scale == .song, chords == .none { XCTAssertTrue(map.joined().allSatisfy { song.allowed.contains($0 % 12) }) }
                            XCTAssertFalse(easy.name(ofKey: 60, in: song).isEmpty)
                        }
                    }
                }
            }
        }
    }

    func testSaving() throws {
        let easy = EasyKeys(notes: .white, scale: .blues, chords: .triad, bass: true)
        XCTAssertEqual(try JSONDecoder().decode(EasyKeys.self, from: JSONEncoder().encode(easy)), easy)
    }

    func testArpeggioIsKept() throws {
        let arpeggio = KeyArpeggio(pattern: .upAndDown, speed: 2, holds: true)
        XCTAssertEqual(try JSONDecoder().decode(KeyArpeggio.self, from: JSONEncoder().encode(arpeggio)), arpeggio)
        XCTAssertEqual(arpeggio.step, 1.0 / 3, accuracy: 1e-9)
        // Of another version, with more speeds.
        XCTAssertEqual(try JSONDecoder().decode(KeyArpeggio.self, from: Data(#"{"pattern":"up","speed":40,"holds":false}"#.utf8)).step, 0.125)
        XCTAssertEqual(KeyArpeggio(speed: -1).step, 1)
    }
}
