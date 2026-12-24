// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class PracticeTests: XCTestCase {
    func testChoosesTheNextSpeed() {
        XCTAssertEqual(PracticeSpeed.next(to: 1, faster: false), 0.95)
        XCTAssertEqual(PracticeSpeed.next(to: 0.7, faster: false), 0.6)
        XCTAssertEqual(PracticeSpeed.next(to: 0.7, faster: true), 0.75)
        XCTAssertEqual(PracticeSpeed.next(to: 0.5, faster: false), 0.5)
        XCTAssertEqual(PracticeSpeed.next(to: 1.2, faster: true), 1.2)
    }

    func testEverythingComesLater() throws {
        var project = Project()
        project.tempo = Tempo(bpm: 90, beats: 3, unit: 4)
        let file = project.addFile("/a/Song.wav", length: 60)
        project.addTrack(name: "Song", file: file)
        project.trimClip(project.clips[0].id, .leading, to: 4)
        project.trimClip(project.clips[0].id, .trailing, to: 24)
        let song = project.clips[0].id
        project.tracks[0].clips[0].fadeIn = 1
        project.tracks[0].clips[0].fadeOut = 2
        let notes = Project.Clip(notes: [Note(start: 1.5, length: 0.5, pitch: 60, velocity: 100)], start: 6, length: 12)
        project.tracks.append(Project.Track(name: "Notes", clips: [notes]))
        project.tracks[0].set(Automation(target: .volume, points: [.init(time: 3, value: 0.5), .init(time: 9, value: 1)]))
        project.addTempoChange(at: 20)
        project.loop = Loop(start: 2, end: 8, on: true)

        let slow = project.slowed(to: 0.5), clip = try XCTUnwrap(slow.clip(song))
        XCTAssertEqual([clip.start, clip.offset, clip.length, clip.fadeIn, clip.fadeOut], [8, 8, 40, 2, 4])
        XCTAssertEqual(clip.stretched?.stretch, Stretch(speed: 0.5))
        XCTAssertEqual(clip.heardPart, try XCTUnwrap(project.clip(song)).heardPart, "the same sound")
        XCTAssertEqual(slow.tempo.bpm, 45)
        XCTAssertEqual(slow.loop, Loop(start: 4, end: 16, on: true))
        XCTAssertEqual(slow.tracks[0].automation(of: .volume)?.points.map(\.time), [6, 18])
        XCTAssertEqual(slow.length, 2 * project.length, accuracy: 1e-9)
        // Notes are at the same beats, so they are heard twice as late.
        let before = try XCTUnwrap(project.clip(notes.id)?.heardNotes(project.tempoMap).first), after = try XCTUnwrap(slow.clip(notes.id)?.heardNotes(slow.tempoMap).first)
        XCTAssertEqual(after.start, 2 * before.start, accuracy: 1e-9)
        XCTAssertEqual(after.length, 2 * before.length, accuracy: 1e-9)
        // And every bar.
        for bar in 0..<20 { XCTAssertEqual(slow.tempoMap.start(ofBar: bar), 2 * project.tempoMap.start(ofBar: bar), accuracy: 1e-9) }
        XCTAssertEqual(project.slowed(to: 1), project)
    }

    func testWhatIsStretchedAlready() throws {
        var project = Project()
        project.addTrack(name: "Song", file: project.addFile("/a/Song.wav", length: 60))
        let id = project.clips[0].id
        project.stretchClips([id], speed: 1.25, pitch: 3)
        let slow = try XCTUnwrap(project.slowed(to: 0.8).clip(id))
        XCTAssertEqual(slow.speed, 1, accuracy: 1e-9)
        XCTAssertEqual(slow.pitch, 3)
        XCTAssertEqual(slow.length, 60, accuracy: 1e-9)
    }

    /// The slowest songs get slower than a tempo can be set.
    func testVerySlow() {
        var project = Project()
        project.tempo = Tempo(bpm: 24)
        XCTAssertEqual(project.slowed(to: 0.5).tempo.bpm, 12)
    }
}
