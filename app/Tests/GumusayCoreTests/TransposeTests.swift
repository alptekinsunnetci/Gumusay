// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class TransposeTests: XCTestCase {
    private func song() -> Project {
        var song = Project()
        let file = song.addFile("/a.wav", length: 8)
        for name in ["Vokal", "Davul"] { song.addTrack(name: name, file: file) }
        var organ = Project.Track(name: "Org")
        organ.instrument = Project.Effect(plugin: "Gumusay:organ", name: "")
        song.tracks.append(organ)
        let clip = song.addClip(on: organ.id, start: 0, length: 4)!
        song.setNotes([Note(start: 0, length: 1, pitch: 60, velocity: 80), Note(start: 1, length: 1, pitch: 72, velocity: 80)], of: clip)
        song.key = Key(note: 0, minor: false)
        song.setChords([HeardChord(time: 0, chord: Chord(root: 0, kind: .major)), HeardChord(time: 4, chord: nil)], ofClip: song.tracks[0].clips[0].id)
        song.intonation = Intonation(Makam.all[0], tonic: 0)
        return song
    }

    func testWholeSong() throws {
        let old = song()
        var new = old
        XCTAssertEqual(old.pitchedTracks, [old.tracks[0].id, old.tracks[2].id])
        new.transpose(old.pitchedTracks, by: -2)
        XCTAssertEqual(new.tracks.map { $0.clips[0].pitch }, [-2, 0, 0])
        XCTAssertEqual(new.tracks[2].clips[0].notes.map(\.pitch), [58, 70])
        XCTAssertEqual(new.tracks.map { $0.clips[0].length }, old.tracks.map { $0.clips[0].length })
        XCTAssertEqual(new.key, Key(note: 10, minor: false))
        XCTAssertEqual(new.chords.first?.chord, Chord(root: 10, kind: .major))
        XCTAssertEqual(new.intonation, Intonation(Makam.all[0], tonic: 10))
        new.transpose(new.pitchedTracks, by: 2)
        XCTAssertEqual(new, old)
    }

    func testOneTrack() {
        var new = song()
        new.transpose([new.tracks[0].id], by: 5)
        XCTAssertEqual(new.tracks[0].clips[0].pitch, 5)
        XCTAssertEqual([new.key, new.chords.first?.chord.map { Key(note: $0.root, minor: false) }], [Key(note: 0, minor: false), Key(note: 0, minor: false)])
    }

    /// All of it or nothing, or the voices would be apart.
    func testTooFar() {
        var new = song()
        let old = new
        XCTAssertFalse(new.canTranspose(new.pitchedTracks, by: 25))
        new.transpose(new.pitchedTracks, by: 25)
        new.transpose(new.pitchedTracks, by: -61)
        XCTAssertEqual(new, old)
        XCTAssertFalse(new.canTranspose([], by: 1))
    }

    /// Also what is tuned by ear stays with its note.
    func testOwnIntonation() {
        var own = Intonation(Makam.all[1], tonic: 9)
        own.set(-31, of: 11)
        let new = own.transposed(by: 5)
        XCTAssertEqual([new.cents[4], Double(new.tonic)], [-31, 2])
        XCTAssertEqual(new.transposed(by: -5), own)
        XCTAssertFalse(new.isPlain)
    }
}
