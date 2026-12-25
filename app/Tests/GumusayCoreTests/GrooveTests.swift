// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

final class GrooveTests: XCTestCase {
    private var project = Project() // 120 beats per minute, in four

    private func clip(at start: Double = 0, _ notes: [(Double, Int)]) -> Project.Clip {
        let track = project.addTrack(name: "A", instrument: Project.Effect(plugin: "Gumusay:drums", name: "Kit"))
        let id = project.addClip(on: track, start: start, length: 8)!
        project.setNotes(notes.map { Note(start: $0.0, length: 0.2, pitch: 42, velocity: $0.1) }, of: id)
        return project.clip(id)!
    }

    private func played(_ notes: [Note], like groove: Groove, amount: Double = 1, origin: Double = 0) -> [Note] {
        let map = project.tempoMap
        var shape = NoteShape()
        (shape.groove, shape.grooveAmount) = (groove, amount)
        return shape.applied(to: notes, Set(notes.map(\.id)), grid: BeatGrid(map, origin: 0, first: 0, last: 16, step: .sixteenth), quarter: { _ in 0.5 }, inBar: { map.placeInBar(ofQuarter: origin + $0) })
    }

    func testLateBackbeatWithAccents() throws {
        // Two bars: the second and the fourth beat are late and loud.
        let beats: [(Double, Int)] = [(0, 70), (1.04, 110), (2, 70), (3.04, 110), (4, 70), (5.04, 110), (6, 70), (7.04, 110)]
        let source = clip(beats)
        let groove = try XCTUnwrap(project.groove(of: source))
        XCTAssertEqual(groove.late.count, 16)
        XCTAssertEqual(groove.accents.compactMap { $0 }, [-20, 20, -20, 20])
        let straight = (0..<4).map { Note(start: Double($0), length: 0.5, pitch: 60, velocity: 80) }
        let new = played(straight, like: groove)
        for (note, wanted) in zip(new, [0, 1.04, 2, 3.04]) { XCTAssertEqual(note.start, wanted, accuracy: 1e-9) }
        XCTAssertEqual(new.map(\.velocity), [60, 100, 60, 100])
        XCTAssertEqual(new.map(\.length), straight.map(\.length))
        XCTAssertEqual(played(straight, like: groove, amount: 0.5)[1].start, 1.02, accuracy: 1e-9)
        XCTAssertEqual(played(straight, like: groove, amount: 0), straight)
        // Loose playing goes to the feel, not beyond it.
        XCTAssertEqual(played([Note(start: 0.97, length: 0.5, pitch: 60, velocity: 80)], like: groove)[0].start, 1.04, accuracy: 1e-9)
    }

    func testSwing() throws {
        // Eighths like triplets, and a clip that begins in the middle of a bar.
        let source = clip(at: 1, (0..<8).flatMap { [(Double($0), 90), (Double($0) + 0.667, 70)] })
        let groove = try XCTUnwrap(project.groove(of: source))
        let straight = (0..<8).map { Note(start: Double($0) / 2, length: 0.2, pitch: 60, velocity: 80) }
        for (index, note) in played(straight, like: groove).enumerated() {
            let swung = index % 2 == 1 ? 0.667 : 0
            XCTAssertEqual(note.start, Double(index / 2) + swung, accuracy: 1e-9)
        }
    }

    func testSixteenthsMakeRoomForAnEighthThatSwings() throws {
        let source = clip((0..<8).flatMap { [(Double($0), 90), (Double($0) + 0.667, 70)] })
        let groove = try XCTUnwrap(project.groove(of: source))
        let straight = (0..<4).map { Note(start: Double($0) / 4, length: 0.2, pitch: 60, velocity: 80) }
        for (note, wanted) in zip(played(straight, like: groove), [0, 0.333, 0.667, 0.833]) { XCTAssertEqual(note.start, wanted, accuracy: 0.001) }
    }

    func testTripletsByHandStay() throws {
        let groove = try XCTUnwrap(project.groove(of: clip((0..<8).map { (Double($0) + 0.03, 80) })))
        let triplets = [0.322, 0.345, 0.655, 0.678].map { (start: Double) in Note(start: start, length: 0.1, pitch: 60, velocity: 80) }
        XCTAssertEqual(played(triplets, like: groove), triplets)
    }

    func testAnEvenLoopHasNoAccents() throws {
        let hits = (0..<8).map { PlayedHit(time: Double($0) * 0.5, strength: $0 % 2 == 0 ? 1 : 1.001) }
        let groove = try XCTUnwrap(project.groove(of: hits))
        XCTAssertTrue(groove.accents.compactMap { $0 }.allSatisfy { abs($0) < 0.1 })
    }

    func testTheLastNoteStaysInTheClip() throws {
        let groove = try XCTUnwrap(project.groove(of: clip((0..<8).map { (Double($0) + 0.03, 80) })))
        let notes = (0..<16).map { Note(start: Double($0), length: 1, pitch: 60, velocity: 80) }
        let new = played(notes, like: groove)
        XCTAssertEqual(new[15].start, 15.03, accuracy: 1e-9)
        XCTAssertEqual(new[15].end, 16, accuracy: 1e-9)
        XCTAssertEqual(new[14].end, 15.03, accuracy: 1e-9)
    }

    func testBarsAndWhatIsBetween() throws {
        let source = clip((0..<8).map { (Double($0) + 0.03, 80) })
        let groove = try XCTUnwrap(project.groove(of: source))
        // Beats that nobody played are like the others, sixteenths stay straight, and so do triplets.
        let notes = [0.25, 1.0 / 3, 11.97].map { (start: Double) in Note(start: start, length: 0.1, pitch: 60, velocity: 80) }
        let new = played(notes, like: groove).map(\.start)
        XCTAssertEqual(new[0], 0.25, accuracy: 1e-9)
        XCTAssertEqual(new[1], 1.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(new[2], 12.03, accuracy: 1e-9)
        project.setTempo(Tempo(bpm: 120, beats: 7, unit: 8))
        XCTAssertEqual(project.tempoMap.placeInBar(ofQuarter: 3.75), 0.25, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(project.groove(of: clip((0..<7).map { (Double($0) / 2, 80) }))).late.count, 14)
    }

    func testTooLittle() {
        XCTAssertNil(project.groove(of: clip([(0, 80), (1, 80), (2, 80)])))
        // A chord is one hit.
        XCTAssertNil(project.groove(of: clip([(0, 80), (0.01, 80), (1, 80), (2, 80)])))
        XCTAssertNil(project.groove(of: [PlayedHit(time: 0, strength: 1)]))
    }

    func testASound() throws {
        let hits = (0..<8).map { (beat: Int) -> PlayedHit in
            let isLate = beat % 2 == 1
            return PlayedHit(time: Double(beat) * 0.5 + (isLate ? 0.02 : 0), strength: isLate ? 3 : 1)
        }
        let groove = try XCTUnwrap(project.groove(of: hits))
        XCTAssertEqual(groove.late[4], 0.04, accuracy: 1e-9)
        XCTAssertEqual(groove.accents[4], 14)
        XCTAssertEqual(groove.accents[0], -14)
    }
}
