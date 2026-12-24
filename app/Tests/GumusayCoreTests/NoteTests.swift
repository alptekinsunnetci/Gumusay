// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class NoteTests: XCTestCase {
    /// An audio track, and one with an instrument and a clip of two bars.
    private func song() -> (project: Project, track: UUID, clip: UUID) {
        var project = Project()
        project.addTrack(name: "Audio", file: project.addFile("/a.wav", length: 10))
        let track = project.addTrack(name: "Keys", instrument: Project.Effect(plugin: "Gumusay:pad", name: "Warm Pad"))
        let clip = project.addClip(on: track, start: 2, length: 4)!
        project.setNotes([Note(start: 0, length: 1, pitch: 60), Note(start: 3, length: 1, pitch: 64), Note(start: 7, length: 4, pitch: 67, velocity: 30)], of: clip)
        return (project, track, clip)
    }

    private func heard(_ project: Project, _ clip: UUID) -> [String] {
        project.clip(clip)!.heardNotes(project.tempoMap).map { "\($0.pitch) \(($0.start * 1000).rounded() / 1000)+\(($0.length * 1000).rounded() / 1000)" }
    }

    func testHeardNotes() {
        var (project, _, clip) = song()
        XCTAssertEqual(heard(project, clip), ["60 0.0+0.5", "64 1.5+0.5", "67 3.5+0.5"], "the last one ends with the clip")
        project.trimClip(clip, .leading, to: 2.25)
        XCTAssertEqual(heard(project, clip), ["64 1.25+0.5", "67 3.25+0.5"], "one that begins before the clip is silent")
        project.trimClip(clip, .leading, to: 1)
        XCTAssertEqual(project.clip(clip)!.length, 5, "there is no file that ends")
        XCTAssertEqual(heard(project, clip), ["60 1.0+0.5", "64 2.5+0.5", "67 4.5+0.5"])
        project.trimClip(clip, .trailing, to: 20)
        XCTAssertEqual(heard(project, clip).last, "67 4.5+2.0")
    }

    func testSplitAndDuplicate() {
        var (project, track, clip) = song()
        project.splitClips([clip], at: 4)
        let parts = project.tracks[1].clips
        XCTAssertEqual(parts.map { heard(project, $0.id) }, [["60 0.0+0.5", "64 1.5+0.5"], ["67 1.5+0.5"]])
        let copies = project.duplicateClips(Set(parts.map(\.id)))
        XCTAssertEqual(copies.count, 2)
        XCTAssertEqual(project.tracks[1].clips.map(\.start), [2, 4, 6, 8])
        XCTAssertEqual(project.tracks[1].clips.map(\.notes.count), [3, 3, 3, 3])
        XCTAssertNil(project.addClip(on: project.tracks[0].id, start: 0, length: 1), "no notes on a track with audio")
        XCTAssertNotNil(project.addClip(on: track, start: 0, length: 1))
    }

    func testTempoMovesNotesButNotAudio() {
        var (project, track, clip) = song()
        project.update(track: track) { $0.set(Automation(target: .volume, points: [.init(time: 4, value: 1)])) }
        project.setTempo(Tempo(bpm: 60))
        XCTAssertEqual(project.tracks[0].clips[0].length, 10)
        XCTAssertEqual([project.clip(clip)!.start, project.clip(clip)!.length], [4, 8])
        XCTAssertEqual(heard(project, clip), ["60 0.0+1.0", "64 3.0+1.0", "67 7.0+1.0"])
        XCTAssertEqual(project.tracks[1].automation(of: .volume)!.points[0].time, 8)
        project.setTempo(Tempo(bpm: 60, beats: 3))
        XCTAssertEqual(project.clip(clip)!.start, 4, "another signature moves nothing")
    }

    func testNotesStayOnInstruments() {
        var (project, track, clip) = song()
        let audio = project.tracks[0].clips[0].id
        XCTAssertEqual(project.possibleMove(of: [clip], by: 1, tracks: -1).tracks, 0)
        XCTAssertEqual(project.possibleMove(of: [audio], by: 1, tracks: 1).tracks, 0)
        project.addTrack(name: "Audio 2", file: project.addFile("/b.wav", length: 1))
        project.addTrack(name: "Bass", instrument: Project.Effect(plugin: "Gumusay:bass", name: "Synth Bass"))
        XCTAssertEqual(project.possibleMove(of: [clip], by: 0, tracks: 2).tracks, 2)
        XCTAssertEqual(project.possibleMove(of: [clip], by: 0, tracks: 1).tracks, 0)
        XCTAssertEqual(project.possibleMove(of: [audio], by: 0, tracks: 3).tracks, 2)
        project.setGain({ _ in 6 }, clips: [clip, audio])
        XCTAssertEqual([project.clip(clip)!.gain, project.clip(audio)!.gain], [0, 6])
        let old = project.tracks[1].instrument!
        project.update(track: track) { $0.set(Automation(target: .effect(old.id, parameter: "x"), points: [.init(time: 0, value: 1)])) }
        project.setInstrument(Project.Effect(plugin: "GM:0", name: "Piano"), of: track)
        XCTAssertEqual(project.tracks[1].chain.map(\.name), ["Piano"])
        XCTAssertEqual(project.tracks[1].automation, [])
    }

    func testAClipGrowsWithItsNotes() {
        var (project, track, clip) = song()
        project.setNotes([Note(start: 10, length: 1, pitch: 60)], of: clip)
        project.extend(clip: clip)
        XCTAssertEqual(project.clip(clip)!.length, 6, "to the end of the bar of the last note")
        project.extend(clip: clip)
        XCTAssertEqual(project.clip(clip)!.length, 6)
        _ = project.addClip(on: track, start: 9, length: 1)
        project.setNotes([Note(start: 15, length: 1, pitch: 60)], of: clip)
        project.extend(clip: clip)
        XCTAssertEqual(project.clip(clip)!.length, 7, "but not into the next clip")
        XCTAssertEqual(project.freePlace(on: track, at: 5.1, length: 100)?.start, nil)
        let place = project.freePlace(on: track, at: 13, length: 8)
        XCTAssertEqual([place?.start, place?.length], [12, 8])
        XCTAssertEqual(project.freePlace(on: track, at: 1, length: 8)?.length, 2)
        XCTAssertEqual(project.freePlace(on: track, at: 10.5, length: 8)?.start, 10, "behind the clip in the same bar")
    }

    func testSavingNeedsTheNewFormat() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func format(_ name: String, _ project: Project, same: Bool = true) throws -> Int? {
            let package = ProjectPackage(url: folder.appending(path: name))
            try package.write(project, current: nil)
            if same { XCTAssertEqual(try package.read(), project) }
            let json = try JSONSerialization.jsonObject(with: Data(contentsOf: package.url.appending(path: "project.json"))) as? [String: Any]
            return json?["format"] as? Int
        }
        var project = song().project
        project.removeClips([project.tracks[0].clips[0].id])
        project = project.withFiles { $0.path }
        XCTAssertEqual(try format("notes.gumusay", project), 2)
        XCTAssertEqual(try format("empty.gumusay", Project()), 1)
        let sound = folder.appending(path: "a.wav")
        try Data("sound".utf8).write(to: sound)
        var sampler = Project()
        sampler.addTrack(name: "A", file: sampler.addFile(sound.path, length: 2))
        var pads = sampler
        _ = sampler.addSampler(from: sampler.clips[0].id, name: "S", instrument: "S", pitch: 0)
        _ = pads.addPads(from: pads.clips[0].id, name: "P", instrument: "S", hits: [0, 1])
        XCTAssertEqual(sampler.tracks[1].instrument?.state, "", "on C3")
        XCTAssertEqual(try format("sampler.gumusay", sampler, same: false), 4)
        XCTAssertEqual(try format("pads.gumusay", pads, same: false), 5)
    }

    // MARK: Piano roll

    private let notes = [Note(start: 0, length: 1, pitch: 60), Note(start: 1.1, length: 0.5, pitch: 72), Note(start: 2, length: 1, pitch: 40)]

    func testMovingTogether() {
        let two = Set(notes.prefix(2).map(\.id))
        let moved = NoteEditing.moved(notes, two, by: -3, semitones: 100, first: -0.5)
        XCTAssertEqual(moved.map(\.start), [-0.5, 0.6000000000000001, 2])
        XCTAssertEqual(moved.map(\.pitch), [115, 127, 40])
        XCTAssertEqual(NoteEditing.moved(notes, [], by: 1, semitones: 1, first: 0), notes)
        XCTAssertEqual(NoteEditing.lengthened(notes, two, by: -0.9).map(\.length), [0.09999999999999998, Note.shortest, 1])
        XCTAssertEqual(NoteEditing.louder(notes, two, by: 50).map(\.velocity), [127, 127, 100])
    }

    func testQuantizeAndDuplicate() {
        let all = Set(notes.map(\.id))
        XCTAssertEqual(NoteEditing.quantized(notes, all, step: 0.5).map(\.start), [0, 1, 2])
        XCTAssertEqual(NoteEditing.quantized(notes, all, step: 1, origin: 0.25).map(\.start), [0.25, 1.25, 2.25])
        let (both, new) = NoteEditing.duplicated(notes, Set(notes.prefix(2).map(\.id)), step: 1)
        XCTAssertEqual(both.count, 5)
        XCTAssertEqual(both.filter { new.contains($0.id) }.map(\.start), [2, 3.1])
    }

    func testLayout() {
        let layout = PianoRollLayout(pointsPerQuarter: 40, rowHeight: 10, first: 0.5)
        let frame = layout.frame(notes[1])
        XCTAssertEqual(frame.minX, 24, accuracy: 1e-9)
        XCTAssertEqual([frame.minY, frame.width, frame.height], [550, 20, 10])
        XCTAssertEqual(layout.pitch(551), 72)
        XCTAssertEqual(layout.pitch(-5), 127)
        XCTAssertEqual(layout.time(24), 1.1, accuracy: 1e-9)
        let middle = layout.hit(notes, CGPoint(x: 30, y: 555))
        XCTAssertEqual(middle?.note.id, notes[1].id)
        XCTAssertEqual(middle?.part, .note)
        XCTAssertEqual(layout.hit(notes, CGPoint(x: 43, y: 555))?.part, .end)
        XCTAssertNil(layout.hit(notes, CGPoint(x: 30, y: 565)))
        XCTAssertEqual(layout.notes(notes, in: CGRect(x: 0, y: 545, width: 100, height: 130)), Set(notes.prefix(2).map(\.id)))
    }

    func testNames() {
        XCTAssertEqual([60, 61, 0, 127].map(Note.name), ["C3", "C♯3", "C-2", "G8"])
        XCTAssertTrue(Note.isBlack(61))
        XCTAssertFalse(Note.isBlack(60))
    }
}
