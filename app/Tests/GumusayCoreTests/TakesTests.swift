// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import GumusayCore

final class TakesTests: XCTestCase {
    /// A track on which `length` seconds were recorded in a loop from 4 to 8.
    private func recorded(_ length: Double, start: Double = 4) throws -> (project: Project, clip: Project.Clip) {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/song.wav", length: 12))
        let id = try record(length, start: start, in: &project)
        return (project, try XCTUnwrap(project.clip(id)))
    }

    private func record(_ length: Double, start: Double = 4, in project: inout Project) throws -> UUID {
        let file = project.addFile("/take \(project.files.count).wav", length: length)
        return try XCTUnwrap(project.addTakes([.init(file: file, start: start)], on: project.tracks[0].id, loop: 4..<8))
    }

    func testRounds() {
        let rounds = Project.rounds(from: 4, length: 9.5, loop: 4..<8)
        XCTAssertEqual(rounds.map(\.origin), [0, 4, 8])
        XCTAssertEqual(rounds.map(\.length), [4, 4, 1.5])
        // A new file after three rounds and a second, in the time that goes on.
        XCTAssertEqual(Project.rounds(from: 17, length: 8, loop: 4..<8).map(\.origin), [3, 7])
        XCTAssertEqual(Project.rounds(from: 2, length: 4, loop: 4..<8).map(\.origin), [2])
        XCTAssertEqual(Project.rounds(from: 4.0004, length: 4, loop: 4..<8).count, 1)
        XCTAssertEqual(Project.rounds(from: 4, length: 9, loop: 4..<4).count, 0)
    }

    func testEveryRoundIsATake() throws {
        var (project, clip) = try recorded(13) // three rounds and a second
        XCTAssertEqual(project.tracks[0].clips.map(\.start), [0, 4, 8], "the song goes on around it")
        XCTAssertEqual(clip.takes.count, 3)
        XCTAssertEqual([clip.start, clip.offset, clip.length], [4, 8, 4], "the last whole round is heard")
        XCTAssertEqual(clip.take, 2)

        // Cut in two, each piece plays another take at the same place.
        project.splitClips([clip.id], at: 6)
        let pieces = project.tracks[0].clips[1...2].map(\.id)
        project.chooseTake(0, clips: [pieces[1]])
        XCTAssertEqual(project.tracks[0].clips[1...2].map(\.offset), [8, 2])
        XCTAssertEqual(project.tracks[0].clips[1...2].map(\.take), [2, 0])
        project.stepTake(-1, clips: Set(pieces))
        XCTAssertEqual(project.tracks[0].clips[1...2].map(\.take), [1, 0], "there is none before the first")
        project.keepTakes(clips: Set(pieces))
        XCTAssertEqual(project.tracks[0].clips[1...2].map(\.offset), [4, 2])
        XCTAssertTrue(project.clips.allSatisfy { $0.takes.isEmpty })
    }

    func testShortRecordings() throws {
        // Stopped before the end of the first round, or just after it.
        for (length, heard) in [(1.5, 1.5), (3, 3), (4.5, 4.0), (3.98, 4.0)] {
            let clip = try recorded(length).clip
            XCTAssertTrue(clip.takes.isEmpty, "\(length)")
            XCTAssertEqual(clip.start, 4)
            XCTAssertEqual(clip.length, heard, accuracy: 0.001, "\(length)")
        }
        // More than half of the second round is worth a take, but the whole
        // one is heard.
        var (project, clip) = try recorded(7)
        XCTAssertEqual([clip.takes.count, clip.take], [2, 0])
        project.splitClips([clip.id], at: 7.5)
        let end = project.tracks[0].clips[2]
        XCTAssertFalse(project.sounds(take: 1, in: end), "it was stopped before")
        project.stepTake(1, clips: [clip.id, end.id])
        XCTAssertEqual(project.tracks[0].clips[1...2].map(\.take), [1, 0])
    }

    func testAnotherRecordingAddsTakes() throws {
        var (project, clip) = try recorded(8.2)
        project.chooseTake(0, clips: [clip.id])
        let id = try record(9, in: &project)
        clip = try XCTUnwrap(project.clip(id))
        XCTAssertEqual(project.tracks[0].clips.count, 3)
        XCTAssertEqual([clip.takes.count, clip.take], [4, 3])
        XCTAssertEqual(clip.offset, 4)
        XCTAssertEqual(project.usedFiles.count, 3, "both recordings are saved")
        project.chooseTake(1, clips: [id])
        XCTAssertEqual(project.clip(id)?.offset, 4)
        XCTAssertNotEqual(project.clip(id)?.file, clip.file)

        // One round over a clip that was recorded without a loop.
        var other = Project()
        other.addTrack(name: "A", file: other.addFile("/a.wav", length: 4), start: 4)
        let added = try record(4, in: &other), second = try XCTUnwrap(other.clip(added))
        XCTAssertEqual([second.takes.count, second.take], [2, 1])
    }

    func testTrimmedAndStretched() throws {
        var (project, clip) = try recorded(8)
        // The second round began in the first one, which is there to be heard.
        project.trimClip(clip.id, .leading, to: 3)
        XCTAssertEqual(project.clip(clip.id)?.offset, 3)
        project.chooseTake(0, clips: [clip.id])
        clip = try XCTUnwrap(project.clip(clip.id))
        XCTAssertEqual([clip.start, clip.offset, clip.length], [4, 0, 4], "before the first there is nothing")

        project.stretchClips([clip.id], speed: 2, pitch: 0)
        project.chooseTake(1, clips: [clip.id])
        clip = try XCTUnwrap(project.clip(clip.id))
        XCTAssertEqual([clip.start, clip.offset, clip.length], [4, 2, 2])
        XCTAssertEqual(clip.heardPart, 4..<8)
    }

    func testNotes() throws {
        var project = Project()
        project.tempo = Tempo(bpm: 120)
        let track = project.addTrack(name: "Keys", instrument: .init(plugin: "Gumusay:electric-piano", name: ""))
        // In the first round, over its end, not in the second, and in a short third.
        let notes = [Note(start: 1, length: 1, pitch: 60), Note(start: 7, length: 3, pitch: 62), Note(start: 17, length: 0.5, pitch: 64)]
        let id = try XCTUnwrap(project.addTakes([.init(notes: notes, start: 4, length: 9)], on: track, loop: 4..<8))
        var clip = try XCTUnwrap(project.clip(id))
        XCTAssertEqual([clip.takes.count, clip.take], [2, 0], "an empty round is no take")
        XCTAssertEqual([clip.start, clip.length], [4, 4])
        XCTAssertEqual(clip.notes.map(\.length), [1, 1], "a round ends with its last note")
        project.setNotes([Note(start: 0, length: 1, pitch: 70)], of: id)
        project.stepTake(1, clips: [id])
        clip = try XCTUnwrap(project.clip(id))
        XCTAssertEqual(clip.notes.map(\.start), [1])
        XCTAssertEqual(clip.notes.map(\.pitch), [64])
        project.stepTake(-1, clips: [id])
        XCTAssertEqual(project.clip(id)?.notes.map(\.pitch), [70], "changes stay with their take")
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)), project)

        let empty = try XCTUnwrap(project.addTakes([.init(notes: [], start: 4, length: 9)], on: track, loop: 4..<8))
        XCTAssertEqual(project.clip(empty)?.length, 9)
    }

    func testStemsAndCopiesKeepTakes() throws {
        var (project, clip) = try recorded(8)
        let source = try XCTUnwrap(clip.file)
        let stem = project.addFile("/vocals.wav", length: 8)
        project.addStems([("Vocals", stem)], of: source, below: project.tracks[0].id)
        let part = project.tracks[1].clips[0]
        XCTAssertEqual([part.takes.count, part.take], [2, 1])
        project.chooseTake(0, clips: [part.id])
        XCTAssertEqual(project.clip(part.id)?.offset, 0)
        XCTAssertEqual(project.clip(part.id)?.file, stem.id)

        _ = try record(4, in: &project)
        clip = project.tracks[0].clips[1]
        let copy = try XCTUnwrap(project.copy(of: [clip.id]))
        var other = Project()
        let new = other.paste(copy, at: 0)
        XCTAssertEqual(other.usedFiles.count, 2)
        XCTAssertEqual(other.clip(try XCTUnwrap(new.first))?.takes, clip.takes)
    }
}
