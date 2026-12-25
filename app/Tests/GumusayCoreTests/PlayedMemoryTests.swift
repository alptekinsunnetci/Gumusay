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
        let clips = capture(at: 40).sorted { $0.start < $1.start }
        // After a long pause it is another clip.
        XCTAssertEqual(clips.map { [$0.start, $0.length] }, [[6, 2], [12, 2]])
        XCTAssertEqual(clips.map { $0.notes.map(\.pitch) }, [[60], [62]])
        XCTAssertEqual(clips[0].notes[0].start, 1, accuracy: 0.03)
        XCTAssertEqual(clips[1].notes[0].start, 0, accuracy: 0.03)
        XCTAssertEqual(clips[1].notes[0].length, 2, accuracy: 0.03)
    }

    private func add(_ start: Double, _ length: Double, _ pitch: Int) throws {
        let clip = try XCTUnwrap(project.addClip(on: track, start: start, length: length))
        project.setNotes([Note(start: 0, length: 1, pitch: pitch), Note(start: 2 * length - 1, length: 1, pitch: pitch + 1)], of: clip)
    }

    func testOtherClipsStay() throws {
        for (start, length, pitch) in [(4.0, 2.0, 40), (10, 4, 42), (20, 4, 44)] { try add(start, length, pitch) }
        run(at: 100, from: 0, seconds: 40)
        play(60, from: 102.5, to: 103)
        play(62, from: 121.2, to: 121.4)
        let before = project.tracks[0].clips
        let new = capture()
        XCTAssertEqual(new.map(\.start).sorted(), [2, 20])
        XCTAssertEqual(project.tracks[0].clips.prefix(3).dropFirst(), before[0...1])
        // The first two seconds of the last one are a take.
        let clip = try XCTUnwrap(new.first { $0.start == 20 })
        XCTAssertEqual(clip.takes.count, 2)
        XCTAssertEqual(clip.takes[0].notes.first?.pitch, 44)
    }

    func testClipsAndGapsBecomeOneTake() throws {
        try add(1, 2, 40)
        try add(4, 3, 42)
        run(at: 100, from: 0, seconds: 10)
        play(60, from: 102.1, to: 105)
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual([clip.start, clip.length], [2, 4])
        XCTAssertEqual(clip.takes.count, 2)
        XCTAssertEqual(clip.takes[0].notes.map(\.pitch), [41, 42])
        XCTAssertEqual(clip.takes[0].notes.map(\.start), [1, 4])
        XCTAssertEqual(project.tracks[0].clips.map { [$0.start, $0.length] }, [[1, 1], [2, 4], [6, 1]])
    }

    func testALoopInALongerClip() throws {
        try add(0, 16, 40)
        project.loop = Loop(start: 0, end: 4, on: true)
        run(at: 100, from: 0, seconds: 6, loop: 0..<4)
        play(60, from: 101, to: 102)
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual([clip.start, clip.length], [0, 4])
        XCTAssertEqual(clip.takes.first?.notes.first?.pitch, 40)
        XCTAssertEqual(project.tracks[0].clips.map(\.length), [4, 12])
    }

    func testARoundThatBeganInItsMiddle() throws {
        project.loop = Loop(start: 0, end: 8, on: true)
        run(at: 100, from: 2, seconds: 14, loop: 0..<8)
        play(60, from: 101, to: 101.5) // 3
        play(62, from: 102, to: 102.5)
        play(64, from: 107, to: 107.5) // 1
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual(clip.takes.count, 2)
        XCTAssertEqual(clip.takes[0].notes.map(\.pitch), [60, 62])
        XCTAssertEqual(clip.takes[0].notes[0].start, 6, accuracy: 0.03)
        XCTAssertEqual(clip.notes.map(\.pitch), [64])
        XCTAssertEqual(clip.notes[0].start, 2, accuracy: 0.03)
    }

    func testBeforeALoop() throws {
        project.loop = Loop(start: 4, end: 8, on: true)
        run(at: 100, from: 0, seconds: 7, loop: 4..<8)
        play(60, from: 102.5, to: 103)
        play(62, from: 105, to: 105.5)
        let clips = capture().sorted { $0.start < $1.start }
        XCTAssertEqual(clips.map { [$0.start, $0.length] }, [[2, 2], [4, 4]])
        XCTAssertEqual(clips.map { $0.notes.map(\.pitch) }, [[60], [62]])
    }

    func testTheLastChordAfterTheSong() throws {
        run(at: 100, from: 0, seconds: 10)
        for step in 0..<10 { play(60 + step, from: 100 + Double(step), to: 100.5 + Double(step)) }
        play(72, from: 110.5, to: 111)
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual(clip.notes.count, 11)
        XCTAssertEqual(clip.notes[10].start, 21, accuracy: 0.03)
        // Something else, that begins after it and goes on, stands alone.
        for step in 0..<8 { play(40 + step, from: 113 + Double(step), to: 113.5 + Double(step)) }
        XCTAssertEqual(memory.phrase(now: 130)?.tones.count, 9, "with the chord, but without the song")
    }

    func testOnePhraseAfterTheOther() throws {
        play(60, from: 100, to: 101)
        play(62, from: 110, to: 111)
        XCTAssertEqual(try XCTUnwrap(capture().first).notes.map(\.pitch), [62])
        memory.forgetPhrase(now: 1000)
        XCTAssertEqual(memory.lastKey, 100)
        XCTAssertEqual(try XCTUnwrap(capture().first).notes.map(\.pitch), [60])
        memory.forgetPhrase(now: 1000)
        XCTAssertTrue(memory.isEmpty)
    }

    func testAKeyThatWasHeldFromThePhraseBefore() throws {
        memory.add(.note(48, velocity: 90), at: 100)
        memory.add(.note(48, velocity: 0), at: 106.2)
        play(60, from: 100.5, to: 101)
        run(at: 106, from: 0, seconds: 3)
        play(62, from: 107, to: 107.5)
        XCTAssertEqual(try XCTUnwrap(capture(at: 20, now: 160).first).notes.map(\.pitch), [62])
        memory.forgetPhrase(now: 160)
        let clip = try XCTUnwrap(capture(at: 20, now: 160).first)
        XCTAssertEqual(clip.notes.map(\.pitch), [48, 60])
        XCTAssertEqual(clip.notes[0].length, 12, accuracy: 0.001, "to the bar in which it was let go")
    }

    func testAnIdeaAfterALoopIsItsOwn() throws {
        project.loop = Loop(start: 0, end: 4, on: true)
        run(at: 100, from: 0, seconds: 8, loop: 0..<4)
        play(60, from: 101, to: 101.5)
        for step in 0..<3 { play(70 + step, from: 109.2 + Double(step), to: 109.7 + Double(step)) }
        XCTAssertEqual(try XCTUnwrap(capture(at: 20).first).notes.map(\.pitch), [70, 71, 72])
        memory.forgetPhrase(now: 1000)
        XCTAssertEqual(try XCTUnwrap(capture(at: 20).first).notes.map(\.pitch), [60])
    }

    func testLettingGoALittleLateIsNoBar() throws {
        let old = try XCTUnwrap(project.addClip(on: track, start: 0, length: 8))
        project.setNotes([Note(start: 9, length: 1, pitch: 40)], of: old)
        run(at: 100, from: 0, seconds: 6)
        play(60, from: 100, to: 101)
        play(62, from: 103, to: 104.05)
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual([clip.start, clip.length], [0, 4])
        XCTAssertEqual(clip.notes[1].start + clip.notes[1].length, 8, accuracy: 0.001)
        XCTAssertEqual(project.tracks[0].clips.last?.notes.map(\.pitch), [40])
    }

    func testTheLastChordCameALittleEarly() throws {
        run(at: 100, from: 0, seconds: 6)
        play(60, from: 100, to: 101)
        play(62, from: 103.94, to: 104.34)
        let clip = try XCTUnwrap(capture().first)
        XCTAssertEqual([clip.start, clip.length], [0, 6])
        XCTAssertEqual(clip.notes[1].length, 0.8, accuracy: 0.01)
    }

    func testARecordingThatEndsBeforeTheLoopLeavesTheRest() throws {
        for (index, start) in [0.0, 4, 8, 12].enumerated() {
            let old = try XCTUnwrap(project.addClip(on: track, start: start, length: 4))
            project.setNotes([Note(start: 1, length: 1, pitch: 40 + index)], of: old)
        }
        let part = Project.Recorded(notes: [Note(start: 0.5, length: 1, pitch: 70)], start: 0, length: 2)
        XCTAssertNotNil(project.addTakes([part], on: track, loop: 0..<16))
        let clips = project.tracks[0].clips.sorted { $0.start < $1.start }
        XCTAssertEqual(clips.map(\.start), [0, 2, 4, 8, 12])
        XCTAssertEqual(clips[0].notes.map(\.pitch), [70])
        XCTAssertEqual(clips[0].takes.count, 2)
        XCTAssertEqual(clips[2...].flatMap(\.notes).map(\.pitch), [41, 42, 43])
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

    /// Where the sound falters, the song goes on a little later, or leaves
    /// something out to catch up. It is still the same song.
    func testAStutterIsNoNewBeginning() throws {
        for (name, lost, isStopped) in [("later", -0.6, false), ("sooner", 0.4, false), ("stopped for a moment", -0.3, true)] {
            setUp()
            for step in 0...90 {
                let later = Double(step) / 30
                // Nobody asks where the song is while everything stands still.
                if lost < 0, later > 1.5, later < 1.5 - lost {
                    if isStopped { memory.follow(time: 100 + later, position: nil) }
                    continue
                }
                memory.follow(time: 100 + later, position: later > 1.5 ? later + lost : later)
            }
            play(60, from: 100.5, to: 101)
            play(62, from: 101.2, to: 101.4)
            play(64, from: 102.5, to: 102.9)
            let clip = try XCTUnwrap(capture(now: 104).first, name)
            XCTAssertEqual(clip.start, 0, name)
            XCTAssertEqual(clip.notes.map(\.pitch), [60, 62, 64], name)
            for (note, start) in zip(clip.notes, [1, 2.4, 5 + 2 * lost]) { XCTAssertEqual(note.start, start, accuracy: 0.03, name) }
        }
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
