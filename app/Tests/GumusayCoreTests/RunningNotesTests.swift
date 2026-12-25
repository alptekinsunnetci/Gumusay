// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

final class RunningNotesTests: XCTestCase {
    private func project() -> Project {
        var project = Project()
        project.setTempo(Tempo(bpm: 60))
        _ = project.addTrack(name: "Keys", instrument: Project.Effect(plugin: "Gumusay:piano", name: "Piano"))
        return project
    }

    func testNotes() throws {
        let song = project()
        var running = RunningNotes(start: 2)
        XCTAssertEqual(running.added(to: song, on: [song.tracks[0].id]), song)
        running.add(.note(60, velocity: 90), at: 3)
        running.add(.note(64, velocity: 80), at: 3.5)
        running.add(.note(60, velocity: 0), at: 4)
        running.add(.control(.sustain, 127), at: 4)
        running.add(at: 6)
        let clip = try XCTUnwrap(running.added(to: song, on: [song.tracks[0].id]).tracks[0].clips.first)
        XCTAssertEqual(clip.start, 2)
        XCTAssertEqual(clip.length, 4)
        XCTAssertEqual(clip.notes.map(\.pitch), [60, 64])
        XCTAssertEqual(clip.notes.map(\.start), [1, 1.5])
        XCTAssertEqual(clip.notes.map(\.length), [1, 2.5]) // the second one is still down
        XCTAssertTrue(running.added(to: song, on: []).clips.isEmpty)
    }

    func testRounds() throws {
        let song = project()
        var running = RunningNotes(start: 4)
        let loop = 4.0..<8.0
        running.add(.note(60, velocity: 90), at: 7.5, loop: loop)
        running.add(at: 4.1, loop: loop)
        running.add(.note(60, velocity: 0), at: 4.5, loop: loop)
        running.add(.note(62, velocity: 90), at: 5, loop: loop)
        running.add(at: 6, loop: loop)
        let clip = try XCTUnwrap(running.added(to: song, on: [song.tracks[0].id]).tracks[0].clips.first)
        XCTAssertEqual(clip.length, 6)
        XCTAssertEqual(clip.notes.map(\.start), [3.5, 5])
        XCTAssertEqual(clip.notes.map(\.length), [1, 1])
    }
}
