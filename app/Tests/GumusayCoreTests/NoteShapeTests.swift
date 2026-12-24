// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class NoteShapeTests: XCTestCase {
    private let grid = BeatGrid(TempoMap(Tempo()), origin: 0, first: 0, last: 16, step: .sixteenth)
    private func shape(_ notes: [Note], _ ids: Set<UUID>? = nil, grid: BeatGrid? = nil, _ change: (inout NoteShape) -> Void) -> [Note] {
        var shape = NoteShape()
        change(&shape)
        return shape.applied(to: notes, ids ?? Set(notes.map(\.id)), grid: grid ?? self.grid, quarter: { _ in 0.5 })
    }

    private func notes(_ starts: [Double], pitch: Int = 60, length: Double = 0.5) -> [Note] { starts.map { Note(start: $0, length: length, pitch: pitch, velocity: 80) } }

    func testNothingChangesAtFirst() {
        let all = notes([0.03, 0.9, 1.4]) + [Note(start: 3, length: 0.01, pitch: 61, velocity: 3)]
        XCTAssertEqual(shape(Array(all.prefix(3))) { _ in }, Array(all.prefix(3)))
        XCTAssertEqual(shape(all, []) { $0.tightness = 1 }, all)
        // Only the selected ones.
        XCTAssertEqual(shape(all, [all[1].id]) { $0.tightness = 1 }.map(\.start), [0.03, 1, 1.4, 3])
    }

    func testTightness() {
        let all = notes([0.04, 0.95, 1.3])
        XCTAssertEqual(shape(all) { $0.tightness = 1 }.map(\.start), [0, 1, 1.25])
        for (new, wanted) in zip(shape(all) { $0.tightness = 0.5 }.map(\.start), [0.02, 0.975, 1.275]) { XCTAssertEqual(new, wanted, accuracy: 1e-9) }
        XCTAssertEqual(shape(all) { $0.tightness = 1 }.map(\.length), all.map(\.length))
        let swinging = BeatGrid(TempoMap(Tempo()), origin: 0, first: 0, last: 16, step: .sixteenth, swing: 0.6)
        XCTAssertEqual(shape(all, grid: swinging) { $0.tightness = 1 }[2].start, 1.3, accuracy: 1e-9)
    }

    func testLooseness() {
        let all = (0..<400).map { Note(start: Double($0 % 60) / 4 + 0.25, length: 0.2, pitch: 60, velocity: 64) }
        let loose = shape(all) { ($0.looseness, $0.liveliness) = (20, 20) }
        let moved = zip(all, loose).map { ($1.start - $0.start) * 500 }, louder = zip(all, loose).map { Double($1.velocity - $0.velocity) }
        for (name, values) in [("time", moved), ("loudness", louder)] {
            XCTAssertLessThanOrEqual(values.map(abs).max()!, 20, name)
            XCTAssertGreaterThan(values.map(abs).max()!, 14, name)
            let average = values.reduce(0, +) / 400
            XCTAssertEqual(average, 0, accuracy: 1.5, name)
            // That of two dice: 1 / √6 of the largest.
            XCTAssertEqual((values.map { ($0 - average) * ($0 - average) }.reduce(0, +) / 400).squareRoot(), 8.2, accuracy: 1, name)
        }
        // Half of it is the same, but nearer.
        let half = shape(all) { $0.looseness = 10 }
        for i in all.indices { XCTAssertEqual((half[i].start - all[i].start) * 2, loose[i].start - all[i].start, accuracy: 1e-9) }
        // A note at the beginning is not lost before it.
        let begin = (0..<50).map { _ in Note(start: 0, length: 1, pitch: 60) }
        XCTAssertTrue(shape(begin) { $0.looseness = 40 }.allSatisfy { $0.start >= 0 })
    }

    func testVelocities() {
        let all = [40, 80, 120].map { Note(start: 0, length: 1, pitch: $0, velocity: $0) }
        XCTAssertEqual(shape(all) { $0.dynamics = 0 }.map(\.velocity), [80, 80, 80])
        XCTAssertEqual(shape(all) { $0.dynamics = 0.5 }.map(\.velocity), [60, 80, 100])
        XCTAssertEqual(shape(all) { $0.dynamics = 2 }.map(\.velocity), [1, 80, 127])
        XCTAssertEqual(shape(all) { $0.loudness = -20 }.map(\.velocity), [20, 60, 100])
    }

    func testLengths() {
        let all = notes([0, 1, 1, 3], length: 0.4)
        XCTAssertEqual(shape(all) { $0.length = 0.5 }.map(\.length), [0.2, 0.2, 0.2, 0.2])
        XCTAssertEqual(shape(all) { $0.legato = true }.map(\.length), [1, 2, 2, 0.4])
        XCTAssertEqual(shape(all) { $0.length = 0 }.map(\.length), Array(repeating: Note.shortest, count: 4))
    }

    func testStrum() {
        let all = [Note(start: 1, length: 2, pitch: 67), Note(start: 1, length: 2, pitch: 60), Note(start: 1.02, length: 2, pitch: 64), Note(start: 4, length: 1, pitch: 60)]
        let up = shape(all) { $0.strum = 20 }
        for (new, wanted) in zip(up.map(\.start), [1.08, 1, 1.06, 4]) { XCTAssertEqual(new, wanted, accuracy: 1e-9) }
        // They end together, as before.
        for (new, old) in zip(up, all) { XCTAssertEqual(new.end, old.end, accuracy: 1e-9) }
        XCTAssertEqual(shape(all) { $0.strum = -20 }[1].start, 1.08, accuracy: 1e-9)
    }

    func testKey() {
        let major = Key(note: 0, minor: false), minor = Key(note: 9, minor: true)
        XCTAssertEqual((60...72).map(major.nearest), [60, 60, 62, 62, 64, 65, 65, 67, 67, 69, 69, 71, 72])
        XCTAssertEqual((0...127).map(major.nearest), (0...127).map(minor.nearest))
        XCTAssertEqual(Key(note: 2, minor: false).nearest(to: 60), 59)
        XCTAssertEqual(Key(note: 1, minor: false).nearest(to: 127), 126)
        XCTAssertEqual(shape(notes([0], pitch: 61)) { $0.key = major }.map(\.pitch), [60])
    }

    func testArpeggio() {
        let chord = [64, 60, 67].map { Note(start: 1, length: 2, pitch: $0, velocity: $0) }, single = Note(start: 4, length: 1, pitch: 50)
        let ids = Set((chord + [single]).map(\.id))
        func pitches(_ arpeggio: Arpeggio, step: Double = 0.25) -> [Int] {
            let (notes, new) = arpeggio.applied(to: chord + [single], ids, step: step)
            XCTAssertEqual(new, Set(notes.map(\.id)))
            XCTAssertTrue(notes.contains(single))
            let played = notes.filter { $0.id != single.id }
            XCTAssertEqual(played.map(\.start), played.indices.map { 1 + Double($0) * step })
            XCTAssertTrue(played.allSatisfy { $0.velocity == $0.pitch && $0.length == step })
            return played.map(\.pitch)
        }
        XCTAssertEqual(pitches(.up), [60, 64, 67, 60, 64, 67, 60, 64])
        XCTAssertEqual(pitches(.down, step: 0.5), [67, 64, 60, 67])
        XCTAssertEqual(pitches(.upAndDown), [60, 64, 67, 64, 60, 64, 67, 64])
        XCTAssertEqual(pitches(.up, step: 3), [60])
        // What is not selected stays.
        XCTAssertEqual(Arpeggio.up.applied(to: chord, [chord[0].id], step: 0.5).notes.count, 3)
    }
}
