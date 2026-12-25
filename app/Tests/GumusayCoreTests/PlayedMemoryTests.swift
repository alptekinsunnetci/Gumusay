// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

final class PlayedMemoryTests: XCTestCase {
    private var project = Project()
    private var track = UUID()
    private var memory = PlayedMemory()

    override func setUp() {
        project = Project() // 120 beats per minute: a bar is two seconds
        track = project.addTrack(name: "Piano", instrument: Project.Effect(plugin: "Gumusay:piano", name: "Piano"))
        memory = PlayedMemory()
    }

    private func play(_ pitch: Int, from: Double, to: Double) {
        memory.add(.note(pitch, velocity: 90), at: from)
        memory.add(.note(pitch, velocity: 0), at: to)
    }

    /// The song plays from `time` on for some seconds. Its position is only
    /// known in steps, like that of the player.
    private func run(at time: Double, from place: Double, seconds: Double, speed: Double = 1, loop: Range<Double>? = nil) {
        for step in 0...Int(seconds * 30) {
            let later = Double(step) / 30
            var position = place + ((later * speed) / 0.01).rounded(.down) * 0.01
            if let loop, position >= loop.upperBound { position = loop.lowerBound + (position - loop.lowerBound).truncatingRemainder(dividingBy: loop.upperBound - loop.lowerBound) }
            memory.follow(time: time + later, position: position, speed: speed, loop: loop)
        }
        memory.follow(time: time + seconds + 0.03, position: nil)
    }

    private func capture(at position: Double = 0, now: Double = 1000) -> [Project.Clip] {
        project.capture(memory, on: [track], at: position, now: now).compactMap { project.clip($0) }
    }

    func testNothingWasPlayed() {
        XCTAssertTrue(memory.isEmpty)
        XCTAssertEqual(capture().count, 0)
        memory.add(.control(.sustain, 127), at: 1)
        memory.add(.note(60, velocity: 0), at: 2)
        XCTAssertTrue(memory.isEmpty)
        XCTAssertEqual(capture().count, 0)
        XCTAssertEqual(project.tracks[0].clips.count, 0)
    }

    func testTheLastPhraseBeginsWithABar() throws {
        play(50, from: 90, to: 90.5) // long before
        play(60, from: 100, to: 100.5)
        play(64, from: 101, to: 103)
        XCTAssertFalse(memory.isEmpty)
        let clip = try XCTUnwrap(capture(at: 4.7).first)
        XCTAssertEqual([clip.start, clip.length], [4, 4])
        XCTAssertEqual(clip.notes.map(\.pitch), [60, 64])
        XCTAssertEqual(clip.notes[1].start, 2, accuracy: 0.001)
        XCTAssertEqual(clip.notes[1].length, 4, accuracy: 0.001)
    }

    func testItGoesWhereNothingIs() throws {
        _ = project.addClip(on: track, start: 2, length: 2)
        _ = project.addClip(on: track, start: 5, length: 2)
        play(60, from: 100, to: 100.5)
        XCTAssertEqual(try XCTUnwrap(capture().first).start, 0)
        play(62, from: 200, to: 203)
        XCTAssertEqual(try XCTUnwrap(capture().first).start, 8, "four seconds are free only there")
        XCTAssertEqual(project.tracks[0].clips.count, 4)
    }

    func testAKeyThatIsStillDownEndsNow() throws {
        memory.add(.note(60, velocity: 80), at: 100)
        XCTAssertEqual(try XCTUnwrap(capture(now: 101).first).notes[0].length, 2, accuracy: 0.001)
    }

    func testPedal() throws {
        memory.add(.control(.sustain, 127), at: 99)
        memory.add(.control(Control.Kind(rawValue: 7), 20), at: 99.5)
        play(60, from: 100, to: 100.2)
        memory.add(.control(.sustain, 0), at: 101)
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual(clip.controls.map(\.value), [127, 0])
        XCTAssertEqual(clip.controls[0].time, 0, accuracy: 0.001)
        XCTAssertEqual(clip.controls[1].time, 2, accuracy: 0.001)
    }

    func testWithTheSongItIsWhereItWasHeard() throws {
        play(40, from: 90, to: 91)
        run(at: 100, from: 3, seconds: 12)
        play(60, from: 103.5, to: 104) // 6.5
        play(62, from: 109, to: 110) // 12
        let clip = try XCTUnwrap(capture(at: 40).first)
        XCTAssertEqual([clip.start, clip.length], [6, 8])
        XCTAssertEqual(clip.notes.map(\.pitch), [60, 62])
        XCTAssertEqual(clip.notes[0].start, 1, accuracy: 0.03)
        XCTAssertEqual(clip.notes[1].start, 12, accuracy: 0.03)
        XCTAssertEqual(clip.notes[1].length, 2, accuracy: 0.01)
    }

    func testAJumpBeginsAnew() throws {
        run(at: 100, from: 0, seconds: 5)
        play(60, from: 101, to: 102)
        run(at: 105.1, from: 20, seconds: 5)
        play(62, from: 107.6, to: 108.1) // 22.5
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual([clip.start, clip.length], [22, 2])
        XCTAssertEqual(clip.notes.map(\.pitch), [62])
    }

    func testRoundsOfALoopAreTakes() throws {
        project.loop = Loop(start: 4, end: 8, on: true)
        run(at: 100, from: 4, seconds: 14, loop: 4..<8)
        play(60, from: 101, to: 101.5)
        play(62, from: 105, to: 105.5)
        play(64, from: 113, to: 113.5) // nothing in the round before
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual([clip.start, clip.length], [4, 4])
        XCTAssertEqual([clip.takes.count, clip.take], [3, 2], "the last one is heard, although the song stopped in it")
        XCTAssertEqual(clip.notes.map(\.pitch), [64])
        XCTAssertEqual(clip.notes[0].start, 2, accuracy: 0.03)
        XCTAssertEqual(clip.takes[1].notes.map(\.pitch), [62])
    }

    func testWhatWasThereIsTheFirstTake() throws {
        let old = try XCTUnwrap(project.addClip(on: track, start: 0, length: 8))
        project.setNotes([Note(start: 5, length: 1, pitch: 70)], of: old)
        run(at: 100, from: 0, seconds: 6)
        play(60, from: 102.5, to: 103)
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual([clip.start, clip.length], [2, 2])
        XCTAssertEqual([clip.takes.count, clip.take], [2, 1])
        XCTAssertEqual(project.tracks[0].clips.count, 3)
    }

    func testSlowlyPractised() throws {
        run(at: 100, from: 0, seconds: 10, speed: 0.5)
        play(60, from: 105, to: 107) // 2.5 to 3.5
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual([clip.start, clip.length], [2, 2])
        XCTAssertEqual(clip.notes[0].start, 1, accuracy: 0.03)
        XCTAssertEqual(clip.notes[0].length, 2, accuracy: 0.03)
    }

    func testAnotherTempo() throws {
        project.tempoChanges = [TempoChange(bar: 2, tempo: Tempo(bpm: 60))] // from 4 seconds on
        run(at: 100, from: 0, seconds: 12)
        play(60, from: 109, to: 110) // a quarter after the bar at 8
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual([clip.start, clip.length], [8, 4])
        XCTAssertEqual(clip.notes[0].start, 1, accuracy: 0.03)
        XCTAssertEqual(clip.notes[0].length, 1, accuracy: 0.03)
    }

    func testOldThingsAreForgotten() {
        play(60, from: 100, to: 101)
        play(62, from: 100 + PlayedMemory.longest + 2, to: 703)
        XCTAssertEqual(memory.phrase(now: 710)?.tones.count, 1)
        memory.forget()
        XCTAssertTrue(memory.isEmpty)
    }
}
