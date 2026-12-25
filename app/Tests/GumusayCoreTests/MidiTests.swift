// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

private func same(_ a: [Note], _ b: [Note]) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy {
        abs($0.start - $1.start) < 0.002 && abs($0.length - $1.length) < 0.002 && $0.pitch == $1.pitch && $0.velocity == $1.velocity
    }
}

final class MidiTests: XCTestCase {
    func testWritesAndReadsMidiFiles() throws {
        let melody = [Note(start: 0, length: 1, pitch: 60, velocity: 90), Note(start: 1, length: 0.5, pitch: 60, velocity: 1), Note(start: 300, length: 2.25, pitch: 127)]
        let beat = [Note(start: 0.5, length: 0.25, pitch: 36, velocity: 127)]
        let file = MidiFile(parts: [.init(name: "Şarkı", program: 19, notes: melody), .init(name: "Davul", isDrums: true, notes: beat)],
                            tempo: Tempo(bpm: 93.5, beats: 7, unit: 8))
        let read = try MidiFile(data: file.data)
        XCTAssert(read.parts.map(\.name) == ["Şarkı", "Davul"])
        XCTAssert(read.parts.map(\.program) == [19, nil])
        XCTAssert(read.parts.map(\.isDrums) == [false, true])
        XCTAssert(same(read.parts[0].notes, melody) && same(read.parts[1].notes, beat))
        XCTAssert(read.tempo == Tempo(bpm: 93.5, beats: 7, unit: 8))
    }

    /// One track with two channels, running status, a note that never ends and
    /// events that do not matter.
    func testReadsOtherMidiFiles() throws {
        let events: [UInt8] = [
            0, 0xff, 0x51, 3, 0x07, 0xa1, 0x20, // 120 BPM
            0, 0xf0, 3, 1, 2, 0xf7, // for a synthesizer
            0, 0xb0, 7, 100,
            0, 0xc1, 5,
            0, 0x90, 60, 100,
            0, 0x91, 40, 80,
            96, 0x90, 60, 0, // ends the first
            0, 62, 70, // the status goes on
            48, 62, 0,
            0, 64, 50,
            0x81, 0x40, 0xff, 0x51, 3, 0x0f, 0x42, 0x40, // slower later
            0, 0xff, 0x2f, 0,
        ]
        let file: [UInt8] = Array("MThd".utf8) + [0, 0, 0, 6, 0, 0, 0, 1, 0, 96] + Array("MTrk".utf8) + [0, 0, 0, UInt8(events.count)] + events
        let midi = try MidiFile(data: Data(file))
        XCTAssert(midi.tempo == Tempo(bpm: 120))
        XCTAssert(midi.parts.map(\.program) == [nil, 5])
        XCTAssert(same(midi.parts[0].notes, [Note(start: 0, length: 1, pitch: 60), Note(start: 1, length: 0.5, pitch: 62, velocity: 70), Note(start: 1.5, length: 2, pitch: 64, velocity: 50)]))
        XCTAssert(same(midi.parts[1].notes, [Note(start: 0, length: 3.5, pitch: 40, velocity: 80)]))

        // Without its end it still has its notes; without a beginning it is none.
        XCTAssert(try MidiFile(data: Data(file.dropLast(20))).parts.count == 2)
        for length in 0..<14 { XCTAssertThrowsError(try MidiFile(data: Data(file.prefix(length)))) }
        for seed in 0..<300 { // damaged ones must not crash
            var damaged = file
            for step in 1...4 { damaged[14 + (seed * 31 * step) % (file.count - 14)] = UInt8(truncatingIfNeeded: seed * 73 + step * 41) }
            _ = try? MidiFile(data: Data(damaged))
        }
    }

    func testProjectsGoToMidiAndBack() throws {
        let organ = Project.Effect(plugin: "GM:19", name: "Church Organ")
        var project = Project()
        project.setTempo(Tempo(bpm: 90, beats: 3, unit: 4))
        let track = project.addTrack(name: "Org", instrument: organ)
        let clip = project.addClip(on: track, start: project.tempo.bar, length: project.tempo.bar)!
        project.setNotes([Note(start: 0, length: 1, pitch: 60), Note(start: 2, length: 9, pitch: 64)], of: clip)
        project.addTrack(name: "Boş", instrument: organ)

        let midi = try MidiFile(data: project.midiFile.data)
        var other = Project()
        other.add(midi, name: "Dosya") { Project.Effect(plugin: "GM:\($0.program!)", name: "Church Organ") }
        XCTAssert(other.tempo == project.tempo)
        XCTAssert(other.tracks.map(\.name) == ["Org"])
        // The second note ends with its clip.
        XCTAssert(same(other.tracks[0].clips[0].notes, [Note(start: 3, length: 1, pitch: 60), Note(start: 5, length: 1, pitch: 64)]))
        XCTAssert(abs(other.length - 2 * project.tempo.bar) < 0.001)

        // Our own instruments become the ones that are most like them.
        project.tracks[0].instrument = Project.Effect(plugin: "Gumusay:strings", name: "")
        XCTAssert(project.midiFile.parts.map(\.program) == [48])
        project.tracks[0].instrument = Project.Effect(plugin: "Gumusay:sampler", name: "")
        XCTAssert(project.midiFile.parts.map(\.program) == [nil])
        for plugin in ["electric-piano", "bells", "organ", "pluck", "bass", "sub-bass", "strings", "lead", "pad"] {
            XCTAssert(Plugin.name(ofBuiltIn: "Gumusay:" + plugin) != nil && Project.Effect(plugin: "Gumusay:" + plugin, name: "").likeGeneralMidi != nil, plugin)
        }

        // A song that has a tempo keeps it.
        other.setTempo(Tempo(bpm: 100))
        other.add(midi, name: "Dosya") { _ in organ }
        XCTAssert(other.tempo == Tempo(bpm: 100) && other.tracks.count == 2)
    }

    func testRecordedNotesBecomeAClip() {
        var project = Project()
        let track = project.addTrack(name: "a", instrument: Project.Effect(plugin: "Gumusay:pad", name: "Pad"))
        let clip = project.addTake([Note(start: 1, length: 1, pitch: 60)], on: track, start: 0.5, length: 3)
        XCTAssert(project.clip(clip!)?.notes.count == 1 && project.clip(clip!)?.start == 0.5 && project.clip(clip!)?.length == 3)
        XCTAssert(project.addTake([], on: UUID(), start: 0, length: 1) == nil)
    }

    func testTheComputerIsAKeyboard() {
        XCTAssert(TypingKeyboard.action(ofKey: 0, octave: 3) == .note(60)) // A
        XCTAssert(TypingKeyboard.action(ofKey: 13, octave: 3) == .note(61)) // W
        XCTAssert(TypingKeyboard.action(ofKey: 40, octave: 2) == .note(60)) // K
        XCTAssert(TypingKeyboard.action(ofKey: 6, octave: 3) == .lower && TypingKeyboard.action(ofKey: 7, octave: 3) == .higher)
        XCTAssert(TypingKeyboard.action(ofKey: 49, octave: 3) == nil) // the space bar plays
        XCTAssert(TypingKeyboard.action(ofKey: 0, octave: 8) == .note(120) && TypingKeyboard.action(ofKey: 39, octave: 8) == nil)
    }
}
