// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest

@testable import GumusayCore

final class TempoMapTests: XCTestCase {
    /// Two bars of 4/4 at 120, two of 3/4 at 60, then 4/4 at 240: the parts
    /// begin at 0, 4 and 10 seconds, and at the quarters 0, 8 and 14.
    private let changes = [TempoChange(bar: 2, tempo: Tempo(bpm: 60, beats: 3)), TempoChange(bar: 4, tempo: Tempo(bpm: 240))]
    private var map: TempoMap { TempoMap(Tempo(), changes) }

    private func project(_ change: (inout Project) -> Void = { _ in }) -> Project {
        var project = Project()
        project.tempoChanges = changes
        change(&project)
        return project
    }

    private func assertEqual(_ a: [Double], _ b: [Double], _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, message, file: file, line: line)
        for (a, b) in zip(a, b) { XCTAssertEqual(a, b, accuracy: 1e-6, message, file: file, line: line) }
    }

    // MARK: Where everything is

    func testWhereThePartsBegin() {
        XCTAssertEqual(map.parts.map(\.bar), [0, 2, 4])
        assertEqual(map.parts.map(\.time), [0, 4, 10])
        assertEqual(map.parts.map(\.quarter), [0, 8, 14])
        XCTAssertFalse(map.isConstant)
        XCTAssertTrue(TempoMap(Tempo()).isConstant)
        for time in [-1, 0, 3.9, 4, 7, 9.99, 10, 12] { XCTAssertEqual(map.seconds(at: map.quarters(at: time)), time, accuracy: 1e-9) }
        assertEqual([-0.5, 3, 5, 10.25].map(map.quarters), [-1, 6, 9, 15])
    }

    func testBars() {
        XCTAssertEqual([0, 1.99, 2, 4, 6.99, 7, 10, 11].map(map.bar), [0, 0, 1, 2, 2, 3, 4, 5])
        assertEqual((0...6).map(map.start), [0, 2, 4, 7, 10, 11, 12])
        assertEqual([3, 5, 10].map(map.barStart), [2, 4, 10])
        assertEqual([0, 3, 4, 5, 9].map(map.barEnd), [0, 4, 4, 7, 10])
        assertEqual([2.9, 3.1, 5.4, 5.6].map(map.nearestBar), [2, 4, 4, 7])
        XCTAssertEqual([0, 3.5, 4, 5, 9.5, 10, 11.25].map(map.position), ["1.1.1", "2.4.1", "3.1.1", "3.2.1", "4.3.3", "5.1.1", "6.2.1"])
        XCTAssertEqual([0, 3.5, 4, 8, 10, 10.25].map(map.rulerText), ["1", "2.4", "3", "4.2", "5", "5.2"])
    }

    func testLines() {
        assertEqual([3.8, 4.4, 4.6, 9.6, 10.1].map(map.nearestBeat), [4, 4, 5, 10, 10])
        assertEqual(map.lines(from: 3, to: 11) { $0.beat }, [3, 3.5, 4, 5, 6, 7, 8, 9, 10, 10.25, 10.5, 10.75, 11])
        // Several bars are counted from the beginning.
        assertEqual(map.lines(from: 0, to: 14) { $0.bar * 4 }, [0, 10, 14])
        assertEqual(map.lines(from: 1, to: 14) { $0.bar * 3 }, [7, 12])
        assertEqual([1, 6, 11, 13].map { map.line(near: $0) { $0.bar * 4 } }, [0, 10, 10, 14])
        XCTAssertEqual(map.lines(from: 5.1, to: 5.9) { $0.beat }, [])
        assertEqual([map.line(nearQuarter: 7.8, step: 1), map.line(nearQuarter: 9.4, step: 3), map.line(nearQuarter: 13.9, step: 3), map.line(nearQuarter: 9.9, step: 1, .down)],
                    [8, 8, 14, 9])
        // With one tempo as always.
        let one = TempoMap(Tempo(bpm: 90))
        assertEqual(one.lines(from: 0, to: 2) { $0.beat }, [0, 2 / 3.0, 4 / 3.0, 2])
        XCTAssertEqual(one.position(61.3), Tempo(bpm: 90).position(61.3))
    }

    func testMarksOfTheRuler() {
        // 40 points for a second: beats do not have the room, and at the end
        // only every other bar does.
        let marks = map.marks(from: 0, to: 12, pointsPerSecond: 40)
        XCTAssertEqual(marks.map(\.text), ["1", "2", "3", "4", "5", nil])
        XCTAssertEqual(marks.compactMap(\.tempo?.bpm), [60, 240])
        assertEqual(marks.map(\.time), [0, 2, 4, 7, 10, 12])
        // A tempo in every bar has no room, but the bars are still counted.
        let many = TempoMap(Tempo(), (1...20).map { TempoChange(bar: $0, tempo: Tempo(bpm: 120 + Double($0))) })
        let crowded = many.marks(from: 0, to: 12, pointsPerSecond: 10)
        XCTAssertEqual(crowded.compactMap(\.text), ["1", "5"])
        XCTAssertEqual(crowded.compactMap(\.tempo), [])
        XCTAssertEqual(crowded.filter(\.isChange).count, 6)
    }

    // MARK: Changing it

    func testAddAndRemove() {
        var project = Project()
        let clip = project.addInstrument([0, 16], length: 16)
        XCTAssertNil(project.addTempoChange(at: 0.4))
        XCTAssertEqual(project.addTempoChange(at: 8.3), 8)
        XCTAssertNil(project.addTempoChange(at: 7.9), "there is one")
        XCTAssertEqual(project.tempoChanges, [TempoChange(bar: 4, tempo: Tempo())])
        XCTAssertEqual(project.clip(clip)?.length, 16)
        project.setTempo(Tempo(bpm: 60), at: 8)
        XCTAssertEqual(project.tempo, Tempo())
        XCTAssertEqual(project.tempo(at: 9).bpm, 60)
        XCTAssertEqual(project.tempo(at: 7).bpm, 120)
        assertEqual(project.starts(clip), [0, 8])
        XCTAssertEqual(project.clip(clip)!.length, 24, accuracy: 1e-9)
        project.setTempo(Tempo(bpm: 240))
        assertEqual(project.starts(clip), [0, 4])
        XCTAssertEqual(project.clip(clip)!.length, 20, accuracy: 1e-9)
        project.removeTempoChange(bar: 4)
        XCTAssertEqual(project.tempoChanges, [])
        assertEqual(project.starts(clip), [0, 4])
        XCTAssertEqual(project.clip(clip)!.length, 8, accuracy: 1e-9)
    }

    func testAudioStaysAndSectionsGoWithNotes() {
        var project = Project()
        let audio = project.addAudio(start: 10, length: 4), notes = project.addInstrument([0], start: 10, length: 2)
        project.addSection("B", at: 10)
        _ = project.addTempoChange(at: 4)
        project.setTempo(Tempo(bpm: 60), at: 4)
        XCTAssertEqual(project.clip(audio)?.start, 10)
        XCTAssertEqual(project.clip(notes)!.start, 16, accuracy: 1e-9)
        XCTAssertEqual(project.sections[0].start, 16, accuracy: 1e-9)
    }

    func testClipsFollowTheTempoWhereTheyAre() {
        var project = Project()
        let id = project.addAudio(start: 4, length: 4)
        project.stretchClips([id], speed: 1, pitch: 0, following: 120)
        _ = project.addTempoChange(at: 4)
        project.setTempo(Tempo(bpm: 60), at: 5)
        XCTAssertEqual(project.clip(id)!.start, 4, accuracy: 1e-9)
        XCTAssertEqual(project.clip(id)!.speed, 0.5, accuracy: 1e-9)
        project.moveClips([id], by: -4, tracks: 0)
        XCTAssertEqual(project.clip(id)!.speed, 1, accuracy: 1e-9)
    }

    // MARK: Clips

    func testNotesKeepTheirBeatsWhenTheyMove() {
        var project = project()
        let id = project.addInstrument([0, 1, 2], length: 2)
        assertEqual(project.starts(id), [0, 0.5, 1])
        project.moveClips([id], by: 4, tracks: 0)
        assertEqual(project.starts(id), [4, 5, 6])
        XCTAssertEqual(project.clip(id)!.length, 4, accuracy: 1e-9)
        // Over a change, and back.
        project.moveClips([id], by: 4, tracks: 0)
        assertEqual(project.starts(id), [8, 9, 10])
        project.moveClips([id], by: -8, tracks: 0)
        assertEqual(project.starts(id), [0, 0.5, 1])
        XCTAssertEqual(project.clip(id)!.length, 2, accuracy: 1e-9)
    }

    func testClipsThatMoveTogetherKeepTheirDistance() {
        var project = project()
        let first = project.addInstrument([0, 1], length: 1)
        let second = project.addClip(on: project.tracks[0].id, start: 1, length: 1)!
        project.setNotes([Note(start: 0, length: 1, pitch: 60)], of: second)
        project.moveClips([first, second], by: 4, tracks: 0)
        assertEqual(project.starts(first) + project.starts(second), [4, 5, 6])
        let copies = project.duplicateClips([first, second])
        XCTAssertEqual(copies.count, 2)
        assertEqual(project.clips.map(\.start), [4, 6, 8, 10])
        assertEqual(project.clips.map(\.end), [6, 8, 10, 10.5])
    }

    func testCutClips() {
        var project = project()
        let id = project.addInstrument([0, 4, 8, 10], length: 7)
        project.splitClips([], at: 5)
        XCTAssertEqual(project.clips.count, 2)
        assertEqual(project.clips.flatMap { clip in clip.heardNotes(project.tempoMap).map { clip.start + $0.start } }, [0, 2, 4, 6])
        project.trimClip(id, .leading, to: 1)
        assertEqual(project.starts(id), [2, 4])
        assertEqual([project.heardQuarters(of: project.clips[1]).lowerBound, project.heardQuarters(of: project.clips[1]).upperBound], [9, 11])
        XCTAssertEqual(project.origin(of: project.clips[1]), 0, accuracy: 1e-9)
    }

    func testCopyAndPaste() throws {
        var project = project()
        let id = project.addInstrument([0, 1, 2], start: 3, length: 3)
        assertEqual(project.starts(id), [3, 3.5, 4])
        let copy = try XCTUnwrap(project.copy(of: [id]))
        var other = Project()
        let there = try XCTUnwrap(other.paste(copy, at: 1).first), here = try XCTUnwrap(project.paste(copy, at: 9).first)
        assertEqual(other.starts(there), [1, 1.5, 2])
        assertEqual(project.starts(here), [9, 10, 10.25])
    }

    func testANewClipEndsWithABar() {
        var project = project()
        let id = project.addInstrument([0], start: 4, length: 3)
        project.setNotes([Note(start: 0, length: 1, pitch: 60), Note(start: 4, length: 1, pitch: 60)], of: id)
        project.extend(clip: id)
        XCTAssertEqual(project.clip(id)!.end, 10, accuracy: 1e-9)
    }

    // MARK: Sections

    func testSectionsTakeTheirTempoAlong() {
        var project = project()
        let id = project.addInstrument([0, 8, 9, 14], length: 12)
        project.addSection("A", at: 0)
        project.addSection("B", at: 4)
        project.addSection("C", at: 10)
        project.moveSection(project.sections[1].id, later: false)
        XCTAssertEqual(project.sections.map(\.name), ["B", "A", "C"])
        assertEqual(project.sections.map(\.start), [0, 6, 10])
        XCTAssertEqual(project.tempo, Tempo(bpm: 60, beats: 3))
        XCTAssertEqual(project.tempoChanges.map(\.bar), [2, 4])
        XCTAssertEqual(project.tempoChanges.map(\.tempo.bpm), [120, 240])
        assertEqual(project.clips.flatMap { clip in clip.heardNotes(project.tempoMap).map { clip.start + $0.start } }, [0, 1, 6, 10])
        XCTAssertNotNil(project.clip(id))
        project.cutSection(project.sections[1].id)
        XCTAssertEqual(project.tempoChanges.map(\.bar), [2])
        XCTAssertEqual(project.tempo(at: 7).bpm, 240)
    }

    // MARK: Files

    func testSaved() throws {
        let project = project()
        let read = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))
        XCTAssertEqual(read.tempoMap, map)
        XCTAssertTrue(read.isSameSong(as: project))
        XCTAssertFalse(Project().isSameSong(as: project))
    }

    func testMidiFiles() throws {
        var project = project()
        let id = project.addInstrument([0, 1, 5, 6.5], start: 3, length: 9)
        project.addSection("C", at: 10)
        let before = project.starts(id)
        let midi = try MidiFile(data: try XCTUnwrap(project.midiFile).data)
        XCTAssertEqual(midi.tempo, Tempo())
        XCTAssertEqual(midi.tempoChanges, changes)
        var other = Project()
        other.add(midi, name: "x") { _ in .init(plugin: "p", name: "p") }
        XCTAssertEqual(other.tempoMap, map)
        assertEqual(other.clips.flatMap { clip in clip.heardNotes(map).map { clip.start + $0.start } }, before)
        XCTAssertEqual(other.sections[0].start, 10, accuracy: 1e-6)
    }

    func testDAWProjects() throws {
        var project = project()
        let audio = project.addAudio(start: 5, length: 6), notes = project.addInstrument([0, 1, 5, 6.5], start: 3, length: 9)
        project.addSection("C", at: 10)
        project.update(track: project.tracks[0].id) { $0.set(Automation(target: .volume, points: [.init(time: 3, value: 0.2), .init(time: 11, value: 0.8)])) }
        let plugin = Plugin(identifier: "Gumusay:sub-bass", name: "Sub", maker: "", isInstrument: true)
        let audioFiles = Dictionary(uniqueKeysWithValues: DAWProject.uses(of: project).map {
            ($0, DAWProject.Audio(path: "audio/a.wav", channels: 2, rate: 48000, length: 60))
        })
        let read = try DAWProject.read(Data(DAWProject.xml(project, version: "1", audio: audioFiles).utf8), plugins: [plugin],
                                       instrument: { _ in .init(plugin: "p", name: "p") }) { path, _ in ("/in/" + path, 60) }
        XCTAssertEqual(read.losses, [])
        XCTAssertEqual(read.project.tempoMap, map)
        assertEqual(read.project.sections.map(\.start), [10])
        let clips = read.project.clips
        assertEqual([clips[0].start, clips[0].length, clips[0].speed], [5, 6, 1])
        assertEqual([clips[1].start, clips[1].length], [3, 9])
        assertEqual(clips[1].heardNotes(map).map { clips[1].start + $0.start }, project.starts(notes))
        let points = read.project.tracks[0].automation(of: .volume)?.points.map(\.time) ?? []
        assertEqual([points.first ?? 0, points.last ?? 0], [3, 11])
        XCTAssertNotNil(project.clip(audio))
    }

    func testTempoOfAnotherProgram() {
        var found = TempoCollector(Tempo())
        found.add(at: 8, signature: (3, 4))
        found.add(at: 8, bpm: 60)
        found.add(at: 11, bpm: 60)
        XCTAssertEqual(found.changes, [TempoChange(bar: 2, tempo: Tempo(bpm: 60, beats: 3))])
        XCTAssertTrue(found.isExact)
        found.add(at: 15, bpm: 70)
        XCTAssertEqual(found.changes.map(\.bar), [2, 4])
        XCTAssertFalse(found.isExact)
    }
}

private extension Project {
    mutating func addAudio(start: Double, length: Double) -> UUID {
        let file = addFile("/a.wav", length: 60)
        addTrack(name: "A", file: file, start: start)
        let id = tracks[tracks.count - 1].clips[0].id
        trimClip(id, .trailing, to: start + length)
        return id
    }

    mutating func addInstrument(_ starts: [Double], start: Double = 0, length: Double) -> UUID {
        let track = addTrack(name: "N", instrument: Effect(plugin: "Gumusay:sub-bass", name: "Sub"))
        let id = addClip(on: track, start: start, length: length)!
        setNotes(starts.map { Note(start: $0, length: 1, pitch: 60) }, of: id)
        return id
    }

    /// When the notes of a clip are heard.
    func starts(_ id: UUID) -> [Double] { clip(id).map { clip in clip.heardNotes(tempoMap).map { clip.start + $0.start } } ?? [] }
}
