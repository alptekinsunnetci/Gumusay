// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class PunchTests: XCTestCase {
    /// One clip of 12 seconds, and what is recorded over its middle.
    private func song() -> Project {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/song.wav", length: 12))
        return project
    }

    private func punch(_ project: inout Project, start: Double, length: Double, into part: Range<Double> = 4..<8) -> UUID? {
        project.punch(.init(file: project.addFile("/take \(project.files.count).wav", length: length), start: start), on: project.tracks[0].id, into: part)
    }

    func testOnlyThePart() throws {
        var project = song()
        let new = try XCTUnwrap(punch(&project, start: 1.99, length: 6.3)) // two seconds before, and a little after
        XCTAssertEqual(project.tracks[0].clips.map(\.start), [0, 4, 8])
        XCTAssertEqual(project.tracks[0].clips.map(\.length), [4, 4, 4])
        XCTAssertEqual(project.tracks[0].clips[2].offset, 8)
        let clip = try XCTUnwrap(project.clip(new))
        XCTAssertEqual(clip.offset, 2.01, accuracy: 1e-9)
        XCTAssertEqual([clip.takes.count, clip.take], [2, 1], "what was there is the first take")
        project.chooseTake(0, clips: [new])
        XCTAssertEqual(project.clip(new)?.file, project.tracks[0].clips[0].file)
        XCTAssertEqual(project.clip(new)?.offset ?? 0, 4, accuracy: 1e-9)

        // Once more, while the old one is heard; then a part of that.
        let again = try XCTUnwrap(punch(&project, start: 2, length: 6.2))
        XCTAssertEqual(project.tracks[0].clips.count, 3)
        XCTAssertEqual(project.clip(again)?.takes.count, 3)
        let inner = try XCTUnwrap(punch(&project, start: 4, length: 3.1, into: 5..<7))
        XCTAssertEqual(project.tracks[0].clips.map(\.start), [0, 4, 5, 7, 8])
        XCTAssertEqual(project.clip(inner)?.takes.count, 4)
        for (take, offset) in [(0, 5.0), (1, 3.01), (2, 3), (3, 1)] {
            project.chooseTake(take, clips: [inner])
            XCTAssertEqual(project.clip(inner)?.offset ?? 0, offset, accuracy: 1e-9, "take \(take)")
        }
    }

    func testStoppedEarly() throws {
        var project = song()
        let before = project.tracks
        XCTAssertNil(punch(&project, start: 2, length: 1.9), "it ended before the part")
        XCTAssertNil(punch(&project, start: 2, length: 2.05))
        XCTAssertEqual(project.tracks, before)
        _ = try XCTUnwrap(punch(&project, start: 2, length: 3))
        XCTAssertEqual(project.tracks[0].clips.map(\.start), [0, 4, 5])
        XCTAssertEqual(project.tracks[0].clips[2].offset, 5, "the old one goes on")
        // On a track that has nothing there.
        var other = song()
        other.removeClips(Set(other.clips.map(\.id)))
        let clip = try XCTUnwrap(punch(&other, start: 2, length: 6.3))
        XCTAssertEqual(other.clip(clip)?.takes.count, 0)
        XCTAssertEqual(other.length, 8, accuracy: 1e-9)
    }

    /// What was played before a short part is no take of its own.
    func testLongLeadIn() throws {
        for length in [2.0, 4] {
            var project = song()
            let clip = try XCTUnwrap(punch(&project, start: 0, length: 6 + length, into: 6..<(6 + length)))
            XCTAssertEqual(project.clip(clip)?.takes.count, 2)
            XCTAssertEqual(project.clip(clip)?.offset ?? 0, 6, accuracy: 1e-9)
            var early = Project()
            early.addTrack(name: "A", file: early.addFile("/song.wav", length: 1))
            let short = try XCTUnwrap(punch(&early, start: 0, length: 7, into: 6..<(6 + length)))
            XCTAssertEqual(early.clip(short)?.takes.count, 0, "one take is none to choose from")
            XCTAssertEqual(early.clip(short)?.length ?? 0, 1, accuracy: 1e-9)
        }
    }

    func testNotes() throws {
        var project = Project()
        let track = project.addTrack(name: "P", instrument: .init(plugin: "Gumusay:bells", name: ""))
        let old = try XCTUnwrap(project.addClip(on: track, start: 0, length: 8))
        project.updateClips([old]) { $0.notes = (0..<16).map { Note(start: Double($0), length: 1, pitch: 60, velocity: 90) } }
        // From 2 s on: in quarters of half a second, one before the part and two in it.
        let notes = [0.0, 4, 6].map { Note(start: $0, length: 1, pitch: 72, velocity: 90) }
        let new = try XCTUnwrap(project.punch(.init(notes: notes, start: 2, length: 4.2), on: track, into: 4..<6))
        XCTAssertEqual(project.clip(new)?.takes.count, 2)
        XCTAssertEqual(project.clip(new)?.notes.map(\.start), [0, 2])
        XCTAssertEqual(project.clip(new)?.notes.map(\.pitch), [72, 72])
        XCTAssertEqual(project.tracks[0].clips.map(\.start), [0, 4, 6])
        project.chooseTake(0, clips: [new])
        let clip = try XCTUnwrap(project.clip(new))
        XCTAssertEqual([clip.offset, clip.length], [4, 2], "the notes of before, at their place")
    }

    func testWhatIsHeardMeanwhile() {
        var project = song()
        project.addTrack(name: "B", file: project.files[0])
        project.loop = Loop(start: 4, end: 8)
        let heard = project.open(4..<8, on: [project.tracks[0].id])
        XCTAssertEqual(heard.tracks[0].clips.map(\.start), [0, 8])
        XCTAssertEqual(heard.tracks[1], project.tracks[1])
        XCTAssertEqual(heard.loop?.on, false)
        XCTAssertEqual(project.leadIn(to: 8, bars: 2), 4) // bars of two seconds
        XCTAssertEqual(project.leadIn(to: 9, bars: 1), 6)
        XCTAssertEqual(project.leadIn(to: 1, bars: 2), 0)
        XCTAssertEqual(project.leadIn(to: 9, bars: 0), 9)
    }
}
