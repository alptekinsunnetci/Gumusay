// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class CopyingTests: XCTestCase {
    private let piano = Project.Effect(plugin: "Gumusay:electric-piano", name: "Piano")

    /// A track with audio and one with notes, at 120 beats per minute.
    private func song() -> Project {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 4), start: 2)
        let track = project.addTrack(name: "Piano", instrument: piano)
        let clip = project.addClip(on: track, start: 4, length: 2)!
        project.setNotes([Note(start: 1, length: 1, pitch: 60)], of: clip)
        return project
    }

    private func row(_ project: Project, _ track: Int) -> [String] {
        project.tracks[track].clips.map { String(format: "%.4g+%.4g:%.4g", $0.start, $0.offset, $0.length) }
    }

    func testPastesWhereTheyComeFrom() throws {
        var project = song()
        XCTAssertNil(project.copy(of: []))
        let copy = try XCTUnwrap(project.copy(of: Set(project.clips.map(\.id))))
        XCTAssertEqual(try JSONDecoder().decode(ClipCopy.self, from: JSONEncoder().encode(copy)), copy)
        let new = project.paste(copy, at: 10)
        XCTAssertEqual(row(project, 0), ["2+0:4", "10+0:4"])
        XCTAssertEqual(row(project, 1), ["4+0:2", "12+0:2"], "as far apart as before")
        XCTAssertEqual(new, [project.tracks[0].clips[1].id, project.tracks[1].clips[1].id])
        XCTAssertEqual(project.clip(project.tracks[1].clips[1].id)?.notes.count, 1)
        // On something else it cuts that away.
        _ = project.paste(copy, at: 4)
        XCTAssertEqual(row(project, 0), ["2+0:2", "4+0:4", "10+0:4"])
    }

    func testPastesOnAnotherTrack() throws {
        var project = song()
        project.tracks.append(Project.Track(name: "B"))
        let audio = try XCTUnwrap(project.copy(of: [project.tracks[0].clips[0].id]))
        _ = project.paste(audio, at: 0, onto: project.tracks[2].id)
        XCTAssertEqual(row(project, 2), ["0+0:4"])
        // Audio cannot go to the piano, and there is nothing below the last track.
        _ = project.paste(audio, at: 0, onto: project.tracks[1].id)
        XCTAssertEqual(project.tracks.map(\.name), ["A", "Piano", "B", "A"])
        let both = try XCTUnwrap(project.copy(of: Set(project.tracks[0...1].flatMap(\.clips).map(\.id))))
        _ = project.paste(both, at: 20, onto: project.tracks[3].id)
        XCTAssertEqual(project.tracks.map(\.name), ["A", "Piano", "B", "A", "Piano"])
        XCTAssertEqual(row(project, 3), ["0+0:4", "20+0:4"])
        XCTAssertEqual(row(project, 4), ["22+0:2"])
        XCTAssertNotEqual(project.tracks[4].instrument?.id, project.tracks[1].instrument?.id)
        XCTAssertEqual(project.tracks[4].instrument?.plugin, piano.plugin)
    }

    func testPastesIntoAnotherProject() throws {
        var old = song()
        old.stretchClips([old.tracks[0].clips[0].id], speed: 1, pitch: 0, following: 120)
        let copy = try XCTUnwrap(old.copy(of: Set(old.clips.map(\.id))))
        var project = Project()
        project.setTempo(Tempo(bpm: 60))
        _ = project.paste(copy, at: 0)
        XCTAssertEqual(project.tracks.map(\.name), ["A", "Piano"])
        XCTAssertEqual(project.usedFiles.map(\.path), ["/a.wav"])
        XCTAssertEqual(row(project, 0), ["0+0:8"], "it follows the tempo")
        XCTAssertEqual(project.tracks[0].clips[0].speed, 0.5)
        XCTAssertEqual(row(project, 1), ["4+0:4"], "a bar after the other one, as before")
        XCTAssertEqual(project.tracks[1].clips[0].heardNotes(project.tempoMap).map(\.start), [1])
        _ = project.paste(copy, at: 8)
        XCTAssertEqual(project.files.count, 1)
        XCTAssertEqual(project.tracks.count, 4, "nothing says that the new tracks are the old ones")
    }

    func testPastesNotes() {
        let notes = [Note(start: 0, length: 1, pitch: 60), Note(start: 2, length: 1, pitch: 64)]
        let (all, new) = NoteEditing.pasted(notes, [Note(start: 5, length: 1, pitch: 70), Note(start: 6, length: 2, pitch: 71)], at: 3)
        XCTAssertEqual(all.map(\.start), [0, 2, 3, 4])
        XCTAssertEqual(new, Set(all.suffix(2).map(\.id)))
        XCTAssertEqual(NoteEditing.pasted(notes, [], at: 3).notes, notes)
    }

    func testTracksAlone() {
        var project = song()
        let (audio, notes) = (project.tracks[0].id, project.tracks[1].id), bus = project.addBus(name: "Bus")
        project.setSend(from: audio, to: bus, -6)
        project.update(track: audio) { $0.volume = -3 }
        project.update(track: Project.masterID) {
            $0.volume = -9
            $0.effects = [Project.Effect(plugin: "x", name: "x")]
            $0.set(Automation(target: .volume, points: [.init(time: 0, value: 0.2)]))
        }
        project.tracks.append(Project.Track(name: "empty"))
        XCTAssertEqual(project.heardTracks.map(\.id), [audio, notes])
        let alone = project.alone(audio)
        XCTAssertEqual(alone.tracks.map(\.mute), [false, true, true])
        XCTAssertEqual(alone.tracks[0], project.tracks[0], "with its fader and what it sends")
        XCTAssertEqual(alone.master.volume, 0)
        XCTAssertEqual(alone.master.effects.map(\.on), [false])
        XCTAssertTrue(alone.master.automation.isEmpty)
        project.update(track: notes) { $0.solo = true }
        XCTAssertEqual(project.heardTracks.map(\.id), [notes])
        XCTAssertEqual(project.alone(notes).tracks.map(\.solo), [false, false, false])
        project.update(track: notes) { ($0.solo, $0.mute) = (false, true) }
        XCTAssertEqual(project.heardTracks.map(\.id), [audio])
        XCTAssertEqual(Project.Track(name: "AC/DC: live\n").fileName(number: 3), "03 AC-DC- live-")
    }

    /// A recording is copied from the project that keeps it.
    func testCopiedFilesOfAPackage() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), package = ProjectPackage(url: folder.appending(path: "A.gumusay"))
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let recording = folder.appending(path: "Recording 1.wav")
        try Data([1]).write(to: recording)
        var project = Project()
        project.addTrack(name: "A", file: project.addFile(recording.path, length: 4))
        let copy = try XCTUnwrap(project.copy(of: Set(project.clips.map(\.id))))
        XCTAssertEqual(copy.paths, [recording.path])
        XCTAssertNil(package.stored(project.files[0]))
        try package.write(project, current: nil)
        try FileManager.default.removeItem(at: recording)
        var other = Project()
        _ = other.paste(copy.withFiles { package.stored($0)?.path ?? $0.path }, at: 0)
        try ProjectPackage(url: folder.appending(path: "B.gumusay")).write(other, current: nil)
        XCTAssertEqual(other.files.map(\.length), [4])
    }
}
