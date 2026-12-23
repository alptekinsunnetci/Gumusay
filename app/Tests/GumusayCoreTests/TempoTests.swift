// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class TempoTests: XCTestCase {
    func testLengths() {
        XCTAssertEqual(Tempo().bar, 2)
        XCTAssertEqual(Tempo(bpm: 90, beats: 3).bar, 2)
        XCTAssertEqual(Tempo(bpm: 120, beats: 6, unit: 8).bar, 1.5)
        XCTAssertEqual(Tempo(bpm: 120, beats: 6, unit: 8).beat, 0.25)
    }

    func testNonsenseIsNotTaken() throws {
        var tempo = Tempo(bpm: 0, beats: 0, unit: 3)
        XCTAssertEqual(tempo, Tempo(bpm: 20, beats: 1, unit: 4))
        tempo.bpm = 1000
        XCTAssertEqual(tempo.bpm, 300)
        let read = try JSONDecoder().decode(Tempo.self, from: Data(#"{"bpm": -5, "beats": 99, "unit": 0}"#.utf8))
        XCTAssertEqual(read, Tempo(bpm: 20, beats: 32, unit: 4))
    }

    func testPosition() {
        XCTAssertEqual(Tempo().position(0), "1.1.1")
        XCTAssertEqual(Tempo().position(2), "2.1.1")
        XCTAssertEqual(Tempo().position(3.7), "2.4.2")
        XCTAssertEqual(Tempo().position(-0.5), "0.4.1")
        XCTAssertEqual(Tempo(bpm: 120, beats: 6, unit: 8).position(1.5 + 0.25 * 5 + 0.13), "2.6.2")
        let odd = Tempo(bpm: 97, beats: 7, unit: 8)
        for bar in 0..<500 { XCTAssertEqual(odd.position(Double(bar) * odd.bar), "\(bar + 1).1.1") }
    }

    func testRuler() {
        let tempo = Tempo()
        XCTAssertEqual(tempo.rulerStep(pointsPerSecond: 40), 2)
        XCTAssertEqual(tempo.rulerStep(pointsPerSecond: 4), 16)
        XCTAssertEqual(tempo.rulerStep(pointsPerSecond: 300), 0.5)
        XCTAssertEqual(tempo.rulerText(0), "1")
        XCTAssertEqual(tempo.rulerText(16), "9")
        XCTAssertEqual(tempo.rulerText(2.5), "2.2")
        let odd = Tempo(bpm: 97, beats: 7, unit: 8)
        XCTAssertEqual(odd.rulerText(300 * odd.bar), "301")
    }

    func testGrid() {
        let tempo = Tempo()
        XCTAssertNil(SnapGrid.off.step(tempo, pointsPerSecond: 100))
        XCTAssertEqual(SnapGrid.bar.step(tempo, pointsPerSecond: 100), 2)
        XCTAssertEqual(SnapGrid.beat.step(tempo, pointsPerSecond: 100), 0.5)
        XCTAssertEqual(SnapGrid.sixteenth.step(tempo, pointsPerSecond: 100), 0.125)
        XCTAssertEqual(SnapGrid.triplet.step(tempo, pointsPerSecond: 100)!, 0.5 / 3, accuracy: 1e-9)
        // Coarser when it gets narrow.
        XCTAssertEqual(SnapGrid.sixteenth.step(tempo, pointsPerSecond: 50), 0.25)
        XCTAssertEqual(SnapGrid.sixteenth.step(tempo, pointsPerSecond: 20), 0.5)
        XCTAssertEqual(SnapGrid.beat.step(tempo, pointsPerSecond: 4), 4)
        XCTAssertEqual(SnapGrid.bar.step(tempo, pointsPerSecond: 0.1), 128)
    }

    func testSnapsToTheGridAndToClips() {
        XCTAssertEqual(TimelineMath.snap(0.97, to: [], grid: 0.5, pointsPerSecond: 100), 1)
        XCTAssertEqual(TimelineMath.snap(0.97, to: [0.96], grid: 0.5, pointsPerSecond: 100), 0.96)
        XCTAssertEqual(TimelineMath.snap(0.8, to: [], grid: 0.5, pointsPerSecond: 100), 0.8)
        XCTAssertEqual(TimelineMath.snap(-0.3, to: [], grid: 0.5, pointsPerSecond: 10), 0)
        // The end of the clip is nearer to a line than its beginning.
        XCTAssertEqual(TimelineMath.snapMove(from: 0, length: 0.75, by: 0.78, to: [], grid: 0.5, pointsPerSecond: 100), 0.75, accuracy: 1e-9)
    }

    func testLoop() {
        func line(_ time: Double) -> Double { TimelineMath.line(time, step: 0.5) }
        let loop = Loop(start: 2, end: 4)
        XCTAssertEqual(loop.part(at: 1.95, reach: 0.1), .start)
        XCTAssertEqual(loop.part(at: 4.05, reach: 0.1), .end)
        XCTAssertEqual(loop.part(at: 3, reach: 0.1), .whole)
        XCTAssertEqual(loop.part(at: 5, reach: 0.1), .new)

        XCTAssertEqual(Loop.dragged(loop, .new, from: 5.9, to: 4.6, line: line), Loop(start: 4.5, end: 6))
        XCTAssertNil(Loop.dragged(loop, .new, from: 5.1, to: 5.2, line: line))
        XCTAssertEqual(Loop.dragged(loop, .start, from: 2, to: 1.1, line: line), Loop(start: 1, end: 4))
        XCTAssertEqual(Loop.dragged(loop, .end, from: 4, to: 0, line: line)?.end, 2.1)
        XCTAssertEqual(Loop.dragged(Loop(start: 2, end: 4, on: false), .whole, from: 3, to: 4.1, line: line), Loop(start: 3, end: 5, on: false))
        XCTAssertEqual(Loop.dragged(loop, .whole, from: 3, to: -9, line: line), Loop(start: 0, end: 2))
        XCTAssertNil(Loop.dragged(nil, .start, from: 0, to: 1, line: line))
    }

    func testTaps() {
        var taps = TapTempo()
        XCTAssertNil(taps.tap(at: 10))
        XCTAssertEqual(taps.tap(at: 10.5), 120)
        XCTAssertEqual(taps.tap(at: 10.98), 122)
        XCTAssertNil(taps.tap(at: 20))
        XCTAssertEqual(taps.tap(at: 21), 60)
    }

    func testProjectsFromBeforeTempo() throws {
        let old = try JSONDecoder().decode(Project.self, from: Data(#"{"files": [], "tracks": []}"#.utf8))
        XCTAssertEqual(old, Project())
        var new = Project()
        new.tempo = Tempo(bpm: 93.5, beats: 3)
        new.loop = Loop(start: 1, end: 2, on: false)
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(new)), new)
        let bad = try JSONDecoder().decode(Project.self, from: Data(#"{"files": [], "tracks": [], "loop": {"start": 5, "end": 1, "on": true}}"#.utf8))
        XCTAssertNil(bad.loop)
    }
}
