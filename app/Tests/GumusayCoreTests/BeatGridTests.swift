// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class BeatGridTests: XCTestCase {
    private func grid(_ tempo: Tempo = Tempo(), bars: Double = 2, step: BeatGrid.Step = .sixteenth, swing: Double = 0.5) -> BeatGrid {
        BeatGrid(TempoMap(tempo), origin: 0, first: 0, last: bars * tempo.bar / tempo.quarter, step: step, swing: swing)
    }

    func testCells() {
        let grid = grid()
        XCTAssertEqual(grid.cells.count, 32)
        XCTAssertEqual(grid.cells.filter(\.isBeat).map(\.start), [0, 1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(grid.cells.compactMap(\.bar), [1, 2])
        XCTAssertEqual(grid.cells[16].bar, 2)
        // Three eighths more than two beats, and steps that do not fit a bar.
        XCTAssertEqual(self.grid(Tempo(beats: 7, unit: 8), bars: 1, step: .eighth).cells.count, 7)
        XCTAssertEqual(self.grid(Tempo(beats: 7, unit: 8), step: .eighthTriplet).cells.compactMap(\.bar), [1, 2])
        for step in BeatGrid.Step.allCases {
            let cells = self.grid(bars: 3, step: step).cells
            XCTAssertEqual(cells.count, Int((12 / step.length).rounded()))
            XCTAssertEqual(cells.filter(\.isBeat).count, 12, step.rawValue)
        }
    }

    /// A clip that begins in the second bar, was trimmed by half a bar, and
    /// ends in another signature.
    func testInASong() {
        let map = TempoMap(Tempo(), [TempoChange(bar: 3, tempo: Tempo(bpm: 90, beats: 3, unit: 4))])
        let grid = BeatGrid(map, origin: 4, first: 2, last: 11, step: .eighth)
        XCTAssertEqual(grid.cells.first?.start, 2)
        XCTAssertNil(grid.cells.first?.bar)
        XCTAssertEqual(grid.cells.compactMap(\.bar), [3, 4])
        XCTAssertEqual(grid.cells.filter { $0.bar != nil }.map(\.start), [4, 8])
        XCTAssertEqual(grid.cells.count, 18)
    }

    func testCellOfANote() {
        let grid = grid()
        XCTAssertEqual(grid.cell(at: 0), 0)
        XCTAssertEqual(grid.cell(at: 0.27), 1)
        XCTAssertEqual(grid.cell(at: 0.95), 4)
        XCTAssertEqual(grid.cell(at: -0.05), 0)
        XCTAssertEqual(grid.cell(at: 7.75), 31)
        XCTAssertNil(grid.cell(at: 8.1))
        XCTAssertNil(grid.cell(at: -1))
        XCTAssertNil(BeatGrid(TempoMap(Tempo()), origin: 0, first: 0, last: 0, step: .eighth).cell(at: 0))
    }

    func testSet() {
        let grid = grid()
        var notes = grid.set([], cell: 4, pitch: 38, velocity: 100)
        XCTAssertEqual(notes.map(\.start), [1])
        XCTAssertEqual(notes.map(\.length), [0.25])
        // What was played a little late is the same cell, and stays late.
        notes[0].start = 1.06
        XCTAssertEqual(grid.set(notes, cell: 4, pitch: 38, velocity: 50).map(\.start), [1.06])
        XCTAssertEqual(grid.set(notes, cell: 4, pitch: 38, velocity: 50).map(\.velocity), [50])
        XCTAssertEqual(grid.set(notes, cell: 4, pitch: 36, velocity: 50).count, 2)
        XCTAssertEqual(grid.set(notes, cell: 4, pitch: 36, velocity: nil), notes)
        XCTAssertEqual(grid.set(notes, cell: 4, pitch: 38, velocity: nil), [])
        XCTAssertEqual(grid.set(notes, cell: 400, pitch: 38, velocity: 1), notes)
    }

    func testSwing() {
        let straight = grid()
        var notes: [Note] = []
        for cell in 0..<8 { notes = straight.set(notes, cell: cell, pitch: 42, velocity: 90) }
        XCTAssertEqual(BeatGrid.swing(of: notes, on: straight) ?? 0, 0.5, accuracy: 1e-9)
        for swing in [2.0 / 3, 0.7, 0.55] {
            // From any swing to any other.
            notes = grid(swing: swing).swung(notes)
            XCTAssertEqual(notes[1].start, swing * 0.5, accuracy: 1e-9)
            XCTAssertEqual(notes[3].start, 0.5 + swing * 0.5, accuracy: 1e-9)
            XCTAssertEqual(notes.enumerated().filter { $0.offset % 2 == 0 }.map(\.element.start), [0, 0.5, 1, 1.5])
            XCTAssertEqual(BeatGrid.swing(of: notes, on: straight) ?? 0, swing, accuracy: 1e-9)
            XCTAssertEqual(notes.map { straight.cell(at: $0.start) }, Array(0..<8))
        }
        XCTAssertEqual(grid(swing: 3).swing, 0.7)
        XCTAssertEqual(grid(step: .eighthTriplet, swing: 0.6).swing, 0.5)
        XCTAssertNil(BeatGrid.swing(of: [notes[0]], on: straight))
        XCTAssertNil(BeatGrid.swing(of: notes, on: grid(step: .eighthTriplet)))
    }

    func testLikelyStep() {
        func notes(_ starts: [Double]) -> [Note] { starts.map { Note(start: $0, length: 0.1, pitch: 36) } }
        XCTAssertEqual(BeatGrid.likelyStep(of: []), .sixteenth)
        XCTAssertEqual(BeatGrid.likelyStep(of: notes([0, 0.5, 1, 1.25])), .sixteenth)
        XCTAssertEqual(BeatGrid.likelyStep(of: notes([0, 2.0 / 3, 1, 5.0 / 3])), .eighthTriplet)
        XCTAssertEqual(BeatGrid.likelyStep(of: notes([0, 0.125, 0.25, 1])), .thirtySecond)
        XCTAssertEqual(BeatGrid.likelyStep(of: notes([0, 0.31, 0.77])), .sixteenth)
    }

    func testRows() {
        let kit = Project.Effect(plugin: "Gumusay:drums", name: "Drums")
        let rows = Drum.rows(of: kit, notes: [Note(start: 0, length: 1, pitch: 56), Note(start: 0, length: 1, pitch: 36), Note(start: 0, length: 1, pitch: 90)])
        XCTAssertEqual(rows?.first?.pitch, 90)
        XCTAssertEqual(rows?.first?.name, Note.name(of: 90))
        XCTAssertEqual(rows?.last?.pitch, 36)
        XCTAssertEqual(rows?.count, 13)
        XCTAssertEqual(Set(rows!.map(\.name)).count, 13)
        XCTAssertNotNil(Drum.rows(of: Project.Effect(plugin: "GM:drums", name: ""), notes: []))
        XCTAssertNil(Drum.rows(of: Project.Effect(plugin: "Gumusay:electric-piano", name: ""), notes: []))
        let names = (0...127).compactMap(Drum.name)
        XCTAssertEqual(Set(names).count, names.count)
    }

    // MARK: Rhythms

    func testRhythmsFitTheirBars() {
        XCTAssertEqual(Set(Rhythm.all.map(\.id)).count, Rhythm.all.count)
        for rhythm in Rhythm.all {
            let grid = grid(Tempo(beats: rhythm.beats, unit: rhythm.unit), bars: 1, step: rhythm.step)
            for lines in rhythm.bars + [rhythm.fill].compactMap(\.self) {
                for (key, line) in lines {
                    XCTAssertEqual(line.count, grid.cells.count, "\(rhythm.id) \(key)")
                    XCTAssertTrue(line.allSatisfy { $0 == "." || Rhythm.velocities[$0] != nil }, "\(rhythm.id) \(key)")
                    XCTAssertNotNil(Drum.name(of: key))
                }
                XCTAssertNotNil(lines[36], rhythm.id)
            }
        }
    }

    func testNotesOfARhythm() throws {
        let rock = try XCTUnwrap(Rhythm.all.first { $0.id == "rock" }), map = TempoMap(Tempo())
        let notes = rock.notes(map, origin: 0, first: 0, last: 32)
        XCTAssertEqual(notes, notes.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) })
        XCTAssertTrue(notes.allSatisfy { $0.start >= 0 && $0.end <= 32 })
        XCTAssertEqual(notes.filter { $0.pitch == 38 && $0.start < 4 }.map(\.start), [1, 3])
        // A fill in the fourth bar, and a cymbal instead of the hi-hat after it.
        XCTAssertFalse(notes.filter { (43...50).contains($0.pitch) && (12..<16).contains($0.start) }.isEmpty)
        XCTAssertEqual(notes.filter { $0.pitch == 49 }.map(\.start), [16])
        XCTAssertFalse(notes.contains { $0.pitch == 42 && $0.start == 16 })
        // The same from a trimmed clip in the middle of a song.
        let later = rock.notes(map, origin: 8, first: 1, last: 5)
        XCTAssertEqual(later.map(\.start).min(), 1)
        XCTAssertTrue(later.allSatisfy { $0.start < 5 })
        XCTAssertEqual(rock.notes(TempoMap(Tempo(beats: 3, unit: 4)), origin: 0, first: 0, last: 12), [])
        // Only in the bars with its signature.
        let mixed = TempoMap(Tempo(), [TempoChange(bar: 1, tempo: Tempo(beats: 3, unit: 4))])
        XCTAssertTrue(rock.notes(mixed, origin: 0, first: 0, last: 10).allSatisfy { $0.start < 4 })
    }

    func testFillAClip() throws {
        var project = Project()
        let rock = try XCTUnwrap(Rhythm.all.first { $0.id == "rock" })
        let track = project.addTrack(name: "D", instrument: Project.Effect(plugin: "Gumusay:drums", name: "D"))
        let clip = try XCTUnwrap(project.addClip(on: track, start: 4, length: 8))
        project.setNotes([Note(start: 0, length: 1, pitch: 90)], of: clip)
        project.fill(clip, with: rock)
        let notes = try XCTUnwrap(project.clip(clip)).notes
        XCTAssertFalse(notes.contains { $0.pitch == 90 })
        XCTAssertEqual(notes.map(\.start).min(), 0)
        XCTAssertEqual(notes.filter { $0.pitch == 38 && $0.start < 12 }.map(\.start), [1, 3, 5, 7, 9, 11])
        // It ends with the clip, in a fill.
        XCTAssertTrue(notes.contains { $0.pitch == 43 })
        XCTAssertTrue(notes.allSatisfy { $0.end <= 16 })
    }

    func testRhythmsAreSeenAsTheyAreWritten() {
        for rhythm in Rhythm.all {
            let tempo = Tempo(beats: rhythm.beats, unit: rhythm.unit), notes = rhythm.notes(TempoMap(tempo), origin: 0, first: 0, last: 8 * tempo.bar / tempo.quarter)
            let grid = grid(tempo, bars: 8, step: rhythm.step)
            XCTAssertEqual(BeatGrid.swing(of: notes, on: grid) ?? rhythm.swing, rhythm.swing, accuracy: 1e-6, rhythm.id)
            // One note in a cell, and each of them has one.
            let places = notes.compactMap { note in grid.cell(at: note.start).map { "\($0) \(note.pitch)" } }
            XCTAssertEqual(Set(places).count, notes.count, rhythm.id)
            if !rhythm.step.canSwing { XCTAssertEqual(BeatGrid.likelyStep(of: notes), rhythm.step, rhythm.id) }
        }
    }
}
