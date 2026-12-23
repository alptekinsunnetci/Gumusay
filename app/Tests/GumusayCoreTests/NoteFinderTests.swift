// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class NoteFinderTests: XCTestCase {
    /// Notes as the model hears them: a key sounds with a level from one
    /// frame to another; its beginning is a peak, unless it was not heard.
    private func activity(_ frames: Int, _ notes: [(key: Int, from: Int, to: Int, level: Float, heard: Bool)]) -> PitchActivity {
        var sounds = [Float](repeating: 0.01, count: frames * 88), begins = sounds
        for note in notes {
            for frame in note.from..<note.to { sounds[frame * 88 + note.key] = note.level }
            if note.heard { begins[note.from * 88 + note.key] = 0.9 }
        }
        return PitchActivity(frames: frames, sounds: sounds, begins: begins)
    }

    func testFindsNotes() {
        let song = activity(400, [(39, 20, 60, 0.8, true), (43, 20, 100, 0.6, true), (39, 60, 90, 0.8, true), (50, 200, 240, 0.7, false), (60, 300, 308, 0.9, true)])
        let found = song.notes(beginning: 0.5, sounding: 0.3).sorted { ($0.start, $0.key) < ($1.start, $1.key) }
        // The same key again is a new note; the last one is too short.
        XCTAssertEqual(found.map(\.key), [39, 43, 39, 50])
        XCTAssertEqual(found.map(\.start), [20, 20, 60, 200])
        XCTAssertEqual(found.map(\.end), [60, 100, 90, 240])
        XCTAssertEqual(found.map { ($0.strength * 10).rounded() }, [8, 6, 8, 7])
        XCTAssertEqual(PitchActivity(frames: 0, sounds: [], begins: []).notes(), [])
        XCTAssertEqual(activity(50, []).notes(), [])
    }

    func testSensitivityFindsQuietNotes() {
        let song = activity(200, [(39, 20, 60, 0.8, true), (50, 100, 140, 0.2, true)])
        XCTAssertEqual(song.notes(sensitivity: 0.5).map(\.pitch), [60])
        XCTAssertEqual(song.notes(sensitivity: 0.9).map(\.pitch), [60, 71])
    }

    func testReadsTheFileOfTheService() {
        let numbers = (0..<2 * 2 * 88).map { Float($0) }
        let data = numbers.reduce(into: Data()) { data, value in withUnsafeBytes(of: value.bitPattern.littleEndian) { data.append(contentsOf: $0) } }
        let read = PitchActivity(data: data)
        XCTAssertEqual(read?.frames, 2)
        XCTAssertEqual(read?.sounds, Array(numbers[..<176]))
        XCTAssertEqual(read?.begins, Array(numbers[176...]))
        XCTAssertNil(PitchActivity(data: data.dropLast(4)))
    }

    func testTimes() {
        XCTAssertEqual(PitchActivity.time(0), 0)
        XCTAssertEqual(PitchActivity.time(142), 36164.0 / 22050, accuracy: 1e-9)
        XCTAssertEqual(PitchActivity.time(143) - PitchActivity.time(142), 256.0 / 22050, accuracy: 1e-9)
    }

    func testNotesOfClips() {
        var project = Project()
        project.setTempo(Tempo(bpm: 60))
        let file = project.addFile("/a.wav", length: 10)
        project.addTrack(name: "Bas", file: file)
        project.addTrack(name: "Son", file: file)
        let track = project.tracks[0].id
        project.splitClips([], at: 4)
        project.moveClips([project.tracks[0].clips[1].id], by: 3, tracks: 0)
        let heard = [HeardNote(start: 1, end: 2, pitch: 40, strength: 0.5), HeardNote(start: 3.5, end: 5, pitch: 41, strength: 1), HeardNote(start: 6, end: 7, pitch: 42, strength: 0.8)]
        let new = project.addTrack(name: "Bas (nota)", instrument: Project.Effect(plugin: "Gumusay:bass", name: "Synth Bass"), below: track, notes: [file.id: heard])
        XCTAssertEqual(project.tracks.map(\.name), ["Bas", "Bas (nota)", "Son"])
        XCTAssertEqual(project.tracks[1].id, new)
        let clips = project.tracks[1].clips
        XCTAssertEqual(clips.map(\.start), [0, 7])
        XCTAssertEqual(clips.map(\.length), [4, 6])
        XCTAssertEqual(clips[0].notes.map(\.pitch), [40, 41])
        XCTAssertEqual(clips[0].notes.map(\.length), [1, 0.5]) // the clip ends
        XCTAssertEqual(clips[1].notes.map(\.pitch), [42])
        XCTAssertEqual(clips[1].notes[0].start, 2, accuracy: 1e-9)
        XCTAssertEqual(clips[0].notes.map(\.velocity), [64, 127])
        XCTAssertNil(project.addTrack(name: "", instrument: Project.Effect(plugin: "", name: ""), below: track, notes: [file.id: []]))
    }
}
