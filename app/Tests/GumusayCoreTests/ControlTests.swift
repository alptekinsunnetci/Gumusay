// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class ControlTests: XCTestCase {
    private func project(_ controls: [Control], start: Double = 2, offset: Double = 0, length: Double = 4) -> (Project, UUID) {
        var song = Project()
        let track = song.addTrack(name: "Piano", instrument: Project.Effect(plugin: "Gumusay:electric-piano", name: "Piano"))
        song.update(track: track) {
            $0.clips = [Project.Clip(notes: [Note(start: 0, length: 1, pitch: 60)], controls: controls, start: start, offset: offset, length: length)]
        }
        return (song, song.clips[0].id)
    }

    private func pedal(_ time: Double, _ down: Bool) -> Control { Control(.sustain, at: time, down ? 127 : 0) }

    func testWhatIsHeard() {
        // At 120 a quarter note lasts half a second.
        let all = [pedal(1, true), Control(.bend, at: 2, 10000), pedal(3, false), pedal(6, true)]
        var (song, id) = project(all)
        XCTAssertEqual(song.clip(id)?.heardControls(song.tempoMap),
                       [pedal(0.5, true), Control(.bend, at: 1, 10000), pedal(1.5, false), pedal(3, true), pedal(4, false), Control(.bend, at: 4, 8192)].sorted { $0.time < $1.time })
        // Cut in the middle of the first one: it is down from there on.
        (song, id) = project(all, offset: 0.75, length: 1)
        XCTAssertEqual(song.clip(id)?.heardControls(song.tempoMap), [pedal(0, true), Control(.bend, at: 0.25, 10000), pedal(0.75, false), Control(.bend, at: 1, 8192)])
        // With another tempo from the third bar on, at 4 seconds.
        (song, id) = project([pedal(4, true), pedal(5, false)], length: 8)
        _ = song.addTempoChange(at: 4)
        song.setTempo(Tempo(bpm: 60), at: 4)
        XCTAssertEqual(song.clip(id)?.heardControls(song.tempoMap).map(\.time) ?? [], [2, 3])
    }

    func testSpans() {
        let all = [pedal(1, true), Control(.sustain, at: 1.5, 90), Control(.sustain, at: 2, 30), pedal(4, true)]
        XCTAssertEqual(ControlEditing.spans(of: .sustain, in: all), [1..<2, 4..<Double.infinity])
        XCTAssertEqual(ControlEditing.spans(of: .bend, in: all), [])
        XCTAssertEqual(ControlEditing.value(of: .sustain, in: all, at: 1.2), 127)
        XCTAssertEqual(ControlEditing.value(of: .bend, in: all, at: 1.2), 8192)
        XCTAssertEqual(ControlEditing.removed(.sustain, at: 1.7, in: all), [pedal(4, true)])
        XCTAssertEqual(ControlEditing.removed(.sustain, at: 5, in: all), Array(all[0...2]))
        XCTAssertEqual(ControlEditing.removed(.sustain, at: 3, in: all), all)
    }

    func testSetting() {
        var all = ControlEditing.set(.sustain, 127, from: 1, to: 2, in: [Control(.modulation, at: 1.5, 60)])
        XCTAssertEqual(all, [pedal(1, true), Control(.modulation, at: 1.5, 60), pedal(2, false)])
        // Two that touch become one.
        all = ControlEditing.set(.sustain, 127, from: 2, to: 3, in: all)
        XCTAssertEqual(ControlEditing.spans(of: .sustain, in: all), [1..<3])
        all = ControlEditing.set(.sustain, 127, from: 0.5, to: 1.5, in: all)
        XCTAssertEqual(ControlEditing.spans(of: .sustain, in: all), [0.5..<3])
        // And let go in the middle.
        all = ControlEditing.set(.sustain, 0, from: 1, to: 2, in: all)
        XCTAssertEqual(ControlEditing.spans(of: .sustain, in: all), [0.5..<1, 2..<3])
        XCTAssertEqual(all.filter { $0.kind == .modulation }.count, 1)
    }

    func testDrawing() {
        let old = [Control(.bend, at: 0, 9000), Control(.bend, at: 1.5, 9500), Control(.bend, at: 3, 8192)]
        let all = ControlEditing.drawn(.bend, from: (2, 12000), to: (1, 8000), step: 0.25, in: old)
        XCTAssertEqual(all, [Control(.bend, at: 0, 9000), Control(.bend, at: 1, 8000), Control(.bend, at: 1.25, 9000), Control(.bend, at: 1.5, 10000),
                             Control(.bend, at: 1.75, 11000), Control(.bend, at: 2, 12000), Control(.bend, at: 3, 8192)])
        XCTAssertEqual(ControlEditing.drawn(.modulation, from: (1, 20), to: (1, 20), step: 0.25, in: []), [Control(.modulation, at: 1, 20)])
    }

    func testMidiFile() throws {
        let (song, _) = project([pedal(1, true), Control(.bend, at: 1.5, 5001), pedal(3, false), Control(.bend, at: 3.5, 8192)])
        let file = song.midiFile
        XCTAssertEqual(file.parts[0].controls, [pedal(5, true), Control(.bend, at: 5.5, 5001), pedal(7, false), Control(.bend, at: 7.5, 8192)])
        let again = try MidiFile(data: file.data)
        XCTAssertEqual(again.parts[0].controls, file.parts[0].controls)
        var other = Project()
        other.add(again, name: "x") { _ in Project.Effect(plugin: "Gumusay:electric-piano", name: "Piano") }
        XCTAssertEqual(other.clips[0].controls, file.parts[0].controls)
        // The level of a channel is not one of them.
        let bytes: [UInt8] = Array("MThd".utf8) + [0, 0, 0, 6, 0, 0, 0, 1, 0, 96] + Array("MTrk".utf8)
            + [0, 0, 0, 20, 0, 0xb0, 7, 100, 0, 1, 64, 0, 0x90, 60, 100, 96, 0x80, 60, 0, 0, 0xff, 0x2f, 0]
        XCTAssertEqual(try MidiFile(data: Data(bytes)).parts[0].controls, [Control(.modulation, at: 0, 64)])
    }

    func testTakes() throws {
        var (song, id) = project([pedal(1, true), pedal(2, false)], start: 0, length: 4)
        let track = song.tracks[0].id
        // Two rounds of two bars; the pedal stays down from one to the next.
        let recorded = Project.Recorded(notes: [Note(start: 1, length: 1, pitch: 60), Note(start: 9, length: 1, pitch: 64)],
                                        controls: [pedal(7, true), pedal(10, false)], start: 0, length: 8)
        id = try XCTUnwrap(song.addTakes([recorded], on: track, loop: 0..<4))
        var clip = try XCTUnwrap(song.clip(id))
        XCTAssertEqual(clip.takes.count, 3)
        XCTAssertEqual(clip.controls, [pedal(0, true), pedal(2, false)])
        song.chooseTake(1, clips: [id])
        clip = try XCTUnwrap(song.clip(id))
        XCTAssertEqual(clip.controls, [pedal(7, true), pedal(8, false)])
        song.chooseTake(0, clips: [id])
        XCTAssertEqual(song.clip(id)?.controls, [pedal(1, true), pedal(2, false)])
        // Saved and opened again, copied and cut.
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(song)), song)
        song.splitClips([id], at: 1)
        XCTAssertEqual(song.clips.count, 2)
        XCTAssertEqual(song.clips.map { $0.heardControls(song.tempoMap).map(\.value) }, [[127, 0], []])
    }

    /// Projects of earlier versions have none.
    func testOlderProjects() throws {
        let (song, _) = project([])
        var text = String(decoding: try JSONEncoder().encode(song), as: UTF8.self)
        XCTAssertTrue(text.contains("\"controls\":[]"))
        text = text.replacingOccurrences(of: "\"controls\":[],", with: "").replacingOccurrences(of: ",\"controls\":[]", with: "")
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: Data(text.utf8)), song)
    }
}
