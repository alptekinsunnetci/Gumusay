// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class StretchTests: XCTestCase {
    /// A track with a file of 16 seconds, at 120 beats per minute.
    private func song() -> Project {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 16))
        return project
    }

    /// The clips of a track as "start+offset:length*speed".
    private func row(_ project: Project, _ track: Int = 0) -> [String] {
        project.tracks[track].clips.map { String(format: "%.4g+%.4g:%.4g*%.4g", $0.start, $0.offset, $0.length, $0.speed) }
    }

    private func ids(_ project: Project) -> Set<UUID> { Set(project.clips.map(\.id)) }

    func testFasterAndSlower() {
        var project = song()
        project.splitClips([], at: 4)
        project.trimClip(project.clips[1].id, .leading, to: 8)
        XCTAssertEqual(row(project), ["0+0:4*1", "8+8:8*1"])
        project.tracks[0].set(Automation(target: .volume, points: [.init(time: 8, value: 0.5)]))
        project.stretchClips(ids(project), speed: 2, pitch: 3)
        XCTAssertEqual(row(project), ["0+0:2*2", "4+4:4*2"], "they stay together")
        XCTAssertEqual(project.clips.map(\.pitch), [3, 3])
        XCTAssertEqual(project.tracks[0].automation(of: .volume)?.points.map(\.time), [4], "and so does what happens to them")
        XCTAssertEqual(project.clips[1].heardPart, 8..<16)
        project.stretchClips([project.clips[1].id], speed: 1, pitch: 0)
        XCTAssertEqual(row(project), ["0+0:2*2", "4+8:8*1"], "a clip alone stays where it is")
        XCTAssertEqual(project.tracks[0].automation(of: .volume)?.points.map(\.time), [4])
        project.stretchClips(ids(project), speed: 100, pitch: -99)
        XCTAssertEqual(project.clips.map(\.speed), [4, 4])
        XCTAssertEqual(project.clips.map(\.pitch), [-24, -24])
    }

    func testTrimsAndSplitsStretchedClips() {
        var project = song()
        project.stretchClips(ids(project), speed: 2, pitch: 0)
        let clip = project.clips[0].id
        project.trimClip(clip, .trailing, to: 3)
        project.trimClip(clip, .trailing, to: 99)
        XCTAssertEqual(row(project), ["0+0:8*2"], "no further than the file")
        project.splitClips([], at: 3)
        XCTAssertEqual(row(project), ["0+0:3*2", "3+3:5*2"])
        let copies = project.duplicateClips(ids(project))
        XCTAssertEqual(row(project), ["0+0:3*2", "3+3:5*2", "8+0:3*2", "11+3:5*2"])
        XCTAssertEqual(copies.count, 2)
    }

    func testPullsTheEnd() {
        var project = song()
        let clip = project.clips[0].id
        project.stretchClip(clip, toEnd: 8)
        XCTAssertEqual(row(project), ["0+0:8*2"])
        project.stretchClip(clip, toEnd: 1)
        XCTAssertEqual(row(project), ["0+0:4*4"], "not faster than that")
        project.stretchClips([clip], speed: 1, pitch: 0, following: 100)
        project.stretchClip(clip, toEnd: 16)
        XCTAssertEqual(project.clips[0].tempo, 120, "it goes on following the tempo")
        XCTAssertEqual(row(project), ["0+0:16*1"])
    }

    func testFollowsTheTempo() {
        var project = song()
        project.addTrack(name: "B", file: project.addFile("/b.wav", length: 10), start: 6)
        project.splitClips([project.clips[0].id], at: 8)
        project.stretchClips(Set(project.tracks[0].clips.map(\.id)), speed: 1, pitch: 0, following: 120)
        XCTAssertEqual(row(project), ["0+0:8*1", "8+8:8*1"])
        project.tracks[0].set(Automation(target: .volume, points: [.init(time: 8, value: 0.5)]))
        let before = project
        project.setTempo(Tempo(bpm: 60))
        XCTAssertEqual(row(project), ["0+0:16*0.5", "16+16:16*0.5"])
        XCTAssertEqual(project.tracks[0].automation(of: .volume)?.points.map(\.time), [16])
        XCTAssertEqual(row(project, 1), ["6+0:10*1"], "other audio stays")
        project.setTempo(Tempo(bpm: 240))
        XCTAssertEqual(row(project), ["0+0:4*2", "4+4:4*2"])
        project.setTempo(Tempo(bpm: 120))
        XCTAssertEqual(row(project), row(before))
    }

    func testFitsASongToTheProject() {
        var project = song()
        project.moveClips(ids(project), by: 1, tracks: 0)
        // It has 100 beats, and a bar begins after half a second.
        project.fit(project.clips[0].id, bpm: 100, bar: 0.5, semitones: -2)
        let clip = project.clips[0]
        XCTAssertEqual(clip.speed, 1.2, accuracy: 1e-9)
        XCTAssertEqual(clip.pitch, -2)
        XCTAssertEqual(clip.length, 16 / 1.2, accuracy: 1e-9)
        XCTAssertEqual(clip.start + 0.5 / 1.2, 2, accuracy: 1e-9, "at the beginning of the second bar")
        // The same again changes nothing: it sounds like 120 beats now.
        var again = project
        again.fit(clip.id, bpm: 120, bar: 0.5 / 1.2)
        XCTAssertEqual(again.clips[0].tempo ?? 0, 100, accuracy: 1e-9)
        XCTAssertEqual(again.clips[0].start, clip.start, accuracy: 1e-9)
        XCTAssertEqual(again.clips[0].pitch, -2)
        // Where there is no room before the first bar, it takes the next one.
        project.moveClips(ids(project), by: -9, tracks: 0)
        project.fit(clip.id, bpm: 120, bar: 0.5 / 1.2)
        XCTAssertEqual(project.clips[0].start + 0.5 / 1.2, 2, accuracy: 1e-9)
    }

    func testStemsAndNotesOfAStretchedClip() throws {
        var project = song()
        project.stretchClips(ids(project), speed: 2, pitch: 5, following: nil)
        project.trimClip(project.clips[0].id, .leading, to: 2)
        let song = try XCTUnwrap(project.clips[0].file), track = project.tracks[0].id
        project.addStems([(name: "Bass", file: project.addFile("/bass.wav", length: 15))], of: song, below: track)
        XCTAssertEqual(row(project, 1), ["2+2:5.5*2"], "a stem that is a second shorter")
        XCTAssertEqual(project.tracks[1].clips[0].pitch, 5)
        let instrument = Project.Effect(plugin: "x", name: "x")
        XCTAssertNotNil(project.addTrack(name: "Notes", instrument: instrument, below: track, notes: [song: [HeardNote(start: 6, end: 8, pitch: 60, strength: 1)]]))
        let note = try XCTUnwrap(project.tracks[1].clips.first?.notes.first)
        XCTAssertEqual([note.start, note.length, Double(note.pitch)], [2, 2, 65], "a second after the clip begins, for a second")
    }

    func testBakes() {
        var project = song()
        XCTAssertEqual(project.baked { _ in nil }, project)
        project.addTrack(name: "B", file: project.addFile("/b.wav", length: 10))
        let (first, second) = (project.clips[0].id, project.clips[1].id)
        project.stretchClips([first], speed: 2, pitch: 0)
        project.stretchClips([second], speed: 1, pitch: 0, following: 120)
        XCTAssertEqual(project.stretchedFiles, [StretchedFile(file: project.clips[0].file!, stretch: Stretch(speed: 2))], "one that follows and is right already needs none")
        let waiting = project.baked { _ in nil }
        XCTAssertEqual(waiting.tracks.map(\.clips.count), [0, 1], "what is not made yet is not heard")
        let made = Project.AudioFile(path: "/made.wav", length: 8)
        let baked = project.baked { _ in made }
        XCTAssertEqual(row(baked), ["0+0:8*1"])
        XCTAssertEqual(baked.usedFiles.map(\.path).sorted(), ["/b.wav", "/made.wav"])
        XCTAssertEqual(baked.clips.map(\.id), project.clips.map(\.id))
        XCTAssertTrue(baked.clips.allSatisfy { $0.tempo == nil })
    }

    func testReadsAndWrites() throws {
        var project = song()
        let plain = try JSONEncoder().encode(project.clips[0])
        project.stretchClips(ids(project), speed: 1, pitch: 2, following: 90)
        let clip = project.clips[0]
        XCTAssertEqual(try JSONDecoder().decode(Project.Clip.self, from: JSONEncoder().encode(clip)), clip)
        // A clip from before version 0.8.
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: plain) as? [String: Any])
        old["speed"] = nil
        old["pitch"] = nil
        let read = try JSONDecoder().decode(Project.Clip.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertTrue(read.stretch.isNone)
        XCTAssertNil(read.tempo)

        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("sound".utf8).write(to: folder.appending(path: "a.wav"))
        var stored = Project()
        stored.addTrack(name: "A", file: stored.addFile(folder.appending(path: "a.wav").path, length: 1))
        for (speed, format) in [(1.0, 1), (1.5, 3)] {
            stored.stretchClips(Set(stored.clips.map(\.id)), speed: speed, pitch: 0)
            let package = ProjectPackage(url: folder.appending(path: "\(format).gumusay"))
            try package.write(stored, current: nil)
            let json = try JSONSerialization.jsonObject(with: Data(contentsOf: package.url.appending(path: "project.json"))) as? [String: Any]
            XCTAssertEqual(json?["format"] as? Int, format, "older versions say that they are too old")
            XCTAssertEqual(try package.read().clips, stored.clips)
        }
    }

    func testKeys() {
        let c = Key(note: 0, minor: false), a = Key(note: 9, minor: true), d = Key(note: 2, minor: false), g = Key(note: 7, minor: false)
        XCTAssertEqual(c.semitones(to: a), 0, "they have the same notes")
        XCTAssertEqual(c.semitones(to: d), 2)
        XCTAssertEqual(d.semitones(to: c), -2)
        XCTAssertEqual(c.semitones(to: g), -5)
        XCTAssertEqual(a.semitones(to: g), -5)
        XCTAssertEqual(c.transposed(by: -3), Key(note: 9, minor: false))
        XCTAssertEqual(c.transposed(by: 26), d)
        let song = HeardSong(tempo: HeardTempo(bpm: 100, firstBar: 1, isSteady: true), key: c).stretched(Stretch(speed: 2, pitch: 2))
        XCTAssertEqual(song.tempo?.bpm, 200)
        XCTAssertEqual(song.tempo?.firstBar, 0.5)
        XCTAssertEqual(song.key, d)
    }
}
